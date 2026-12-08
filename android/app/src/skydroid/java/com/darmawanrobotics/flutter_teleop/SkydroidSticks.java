package com.darmawanrobotics.flutter_teleop;

import android.content.Context;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import com.skydroid.rcsdk.KeyManager;
import com.skydroid.rcsdk.RCSDKManager;
import com.skydroid.rcsdk.SDKManagerCallBack;
import com.skydroid.rcsdk.common.DeviceType;
import com.skydroid.rcsdk.common.callback.CompletionCallbackWith;
import com.skydroid.rcsdk.common.callback.KeyListener;
import com.skydroid.rcsdk.common.error.SkyException;
import com.skydroid.rcsdk.key.RemoteControllerKey;
import com.skydroid.rcsdk.utils.RCSDKUtils;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;

/**
 * The sticks, keys and switches of a Skydroid handheld (H12, H12 Pro, H16, ...) through
 * Skydroid's RC SDK (rcsdk-*.aar in android/app/libs). The H12 answers a request for its
 * channel values (asked every PERIOD_MS, one request at a time); the H16 pushes them.
 * stats() tells how fast the H12 answered.
 *
 * On any other device (a phone, a tablet) the SDK is never started: it knows the handhelds by
 * their model, and on an unknown one it would only fail. Every call into it is guarded, so a
 * problem of the SDK reports a state and never stops the app.
 */
public final class SkydroidSticks {
    /** Channel values (about 1050..1950, 1500 centred) and the link state, on the main thread. */
    public interface Listener {
        void onChannels(int[] channels);

        void onState(String state);
    }

    private static final long PERIOD_MS = 20; // 50 Hz; a slow answer skips a turn (one at a time)
    private static final long STUCK_MS = 400; // a request without an answer: ask again

    private final Context context;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final AnswerTimes times = new AnswerTimes(TimeUnit.MILLISECONDS.toNanos(STUCK_MS));
    private Listener listener;
    private ScheduledExecutorService poller;
    private boolean initialized;
    private boolean reading;

    private final KeyListener<int[]> pushed = (old, value) -> {
        if (value != null) deliver(value);
    };

    /**
     * One request for the channel values. Each request is its own callback, so an answer is timed
     * against the request it answers, a late one too (see ask()).
     */
    private final class Request implements CompletionCallbackWith<int[]> {
        private final long sent; // System.nanoTime() when ask() sent it

        Request(long sent) {
            this.sent = sent;
        }

        @Override
        public void onSuccess(int[] value) {
            times.answered(sent, System.nanoTime());
            if (value != null) deliver(value);
        }

        @Override
        public void onFailure(SkyException error) {
            times.failed();
        }
    }

    public SkydroidSticks(Context context) {
        this.context = context.getApplicationContext();
    }

    /** True: this build has Skydroid's SDK and runs on a Skydroid handheld. */
    public static boolean available() {
        try {
            return RCSDKUtils.getDeviceType() != DeviceType.UNKNOWN;
        } catch (Throwable error) {
            return false;
        }
    }

    /** The handheld the SDK recognizes (H12, H12Pro, H16, ...), UNKNOWN on any other device. */
    public static String device() {
        try {
            return RCSDKUtils.getDeviceType().name();
        } catch (Throwable error) {
            return "UNKNOWN";
        }
    }

    /**
     * Read the sticks for listener. force: also on a model the SDK does not recognize (the H12's
     * sticks chosen in the app's settings), for a handheld with an unexpected model name.
     */
    public synchronized void start(Listener listener, boolean force) {
        this.listener = listener;
        if (!force && !available()) {
            report("not a Skydroid handheld (" + Build.MODEL + ")");
            return;
        }
        try {
            connect();
        } catch (Throwable error) {
            report("failed: " + error);
        }
    }

    private void connect() {
        if (!initialized) {
            initialized = true;
            RCSDKManager.INSTANCE.initSDK(context, new SDKManagerCallBack() {
                @Override
                public void onRcConnected() {
                    report("connected");
                    read();
                }

                @Override
                public void onRcConnectFail(SkyException error) {
                    report("failed: " + (error == null ? "?" : error.getMessage()));
                }

                @Override
                public void onRcDisconnect() {
                    report("disconnected");
                }
            });
        }
        report("connecting");
        RCSDKManager.INSTANCE.connectToRC();
    }

    public synchronized void stop() {
        listener = null;
        if (poller != null) {
            poller.shutdownNow();
            poller = null;
        }
        if (!initialized) return; // never started: nothing to release
        try {
            KeyManager.INSTANCE.cancelListen(pushed);
            RCSDKManager.INSTANCE.disconnectRC(); // else the port stays taken
        } catch (Throwable error) {
            // the app goes on; the SDK is started again with the next listener
        }
        reading = false;
    }

    /**
     * How fast the H12 answered since the last call, then a new window: the answers (n), their
     * 50th, 95th and 99th percentile and the slowest in ms (p50_ms, p95_ms, p99_ms, max_ms), and
     * the turns the poller skipped while an answer was still coming (skipped). n is 0 on the
     * pushed path (H16), which asks nothing, and before the first reading. Called on the main
     * thread.
     */
    public Map<String, Object> stats() {
        return times.take();
    }

    private synchronized void read() {
        if (reading) return;
        reading = true;
        times.reset(); // a new reading starts a new window, with no request out
        try {
            if (RCSDKManager.INSTANCE.getDeviceType() == DeviceType.H16) {
                KeyManager.INSTANCE.listen(RemoteControllerKey.INSTANCE.getKeyH16Channels(), pushed);
                return;
            }
        } catch (Throwable error) {
            report("failed: " + error);
            reading = false;
            return;
        }
        poller = Executors.newSingleThreadScheduledExecutor();
        poller.scheduleAtFixedRate(this::ask, 0, PERIOD_MS, TimeUnit.MILLISECONDS);
    }

    /**
     * One turn of the poller. A request goes out when the previous one was answered or failed, so
     * one is out at a time, and a turn while it is out is skipped. Only after STUCK_MS without an
     * answer does a new one go out: the SDK queues it behind the stuck one (one request per key at
     * a time, each failed after 2 s), and the stuck one may still answer, late. That answer is
     * timed against its own request and, like any answer, lets the next turn ask.
     */
    private void ask() {
        long now = System.nanoTime();
        if (!times.ask(now)) return; // the previous answer is still coming
        try {
            KeyManager.INSTANCE.get(RemoteControllerKey.INSTANCE.getKeyChannels(), new Request(now));
        } catch (Throwable error) {
            times.failed(); // a scheduled task that throws is never run again: keep asking
        }
    }

    private void deliver(int[] channels) {
        final int[] copy = channels.clone();
        main.post(() -> {
            Listener l = listener;
            if (l != null) l.onChannels(copy);
        });
    }

    private void report(String state) {
        main.post(() -> {
            Listener l = listener;
            if (l != null) l.onState(state);
        });
    }

    /**
     * The H12's answer times for stats(), and the request the poller waits for. The poller asks,
     * an SDK thread answers and the main thread takes the window, so every access holds the lock.
     * Times are System.nanoTime() values, passed in by the caller.
     */
    static final class AnswerTimes {
        /** Answers kept per window: 10 s at 20 ms is 500, twice that leaves headroom. */
        static final int KEPT = 1024;

        private final long stuck; // a request this long without an answer: ask again
        private final long[] took = new long[KEPT]; // the newest answers, the oldest overwritten
        private int next; // where the next answer goes in took
        private long count; // answers in this window, also those no longer kept
        private long max; // the slowest answer in this window, also one no longer kept
        private long skipped; // turns in this window skipped while an answer was still coming
        private boolean waiting; // a request is out without an answer
        private long since; // when that request was sent

        AnswerTimes(long stuck) {
            this.stuck = stuck;
        }

        /**
         * A turn of the poller at now: true when it sends a request, false when it skips the turn
         * because the request it waits for was sent less than stuck ago.
         */
        synchronized boolean ask(long now) {
            if (waiting && now - since < stuck) {
                skipped++;
                return false;
            }
            waiting = true;
            since = now;
            return true;
        }

        /** The answer at now to the request sent at sent. */
        synchronized void answered(long sent, long now) {
            waiting = false;
            long time = now - sent;
            took[next] = time;
            next = (next + 1) % KEPT;
            count++;
            max = Math.max(max, time);
        }

        /** A request failed, or could not be sent: the next turn asks again. */
        synchronized void failed() {
            waiting = false;
        }

        /** A new window, with no request out. */
        synchronized void reset() {
            waiting = false;
            next = 0;
            count = 0;
            max = 0;
            skipped = 0;
        }

        /**
         * This window as stats() gives it, then a new window. The percentiles are by nearest rank
         * over the kept answers, sorted outside the lock.
         */
        Map<String, Object> take() {
            long[] sorted;
            long n;
            long slowest;
            long skips;
            synchronized (this) {
                sorted = Arrays.copyOf(took, (int) Math.min(count, KEPT));
                n = count;
                slowest = max;
                skips = skipped;
                next = 0;
                count = 0;
                max = 0;
                skipped = 0;
            }
            Arrays.sort(sorted);
            Map<String, Object> stats = new HashMap<>();
            stats.put("n", n);
            stats.put("p50_ms", ms(rank(sorted, 50)));
            stats.put("p95_ms", ms(rank(sorted, 95)));
            stats.put("p99_ms", ms(rank(sorted, 99)));
            stats.put("max_ms", ms(slowest));
            stats.put("skipped", skips);
            return stats;
        }

        /** The p-th percentile by nearest rank, the ceil(p% of n)-th smallest; 0 without any. */
        static long rank(long[] sorted, int p) {
            if (sorted.length == 0) return 0;
            return sorted[(p * sorted.length + 99) / 100 - 1];
        }

        private static double ms(long nanos) {
            return nanos / 1e6;
        }
    }
}
