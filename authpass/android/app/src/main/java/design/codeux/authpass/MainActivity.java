package design.codeux.authpass;

import android.provider.Settings;

import org.jetbrains.annotations.NotNull;

import java.io.File;
import java.io.IOException;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;

import io.flutter.embedding.android.FlutterFragmentActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterFragmentActivity {
    private static final String CHANNEL = "app.authpass/misc";
    private static final Executor outcomeWorker = Executors.newSingleThreadExecutor();

    public interface EngineObserver {
        void attach(FlutterEngine engine, boolean launcher);
        void detach(FlutterEngine engine);
        default void foreground(FlutterEngine engine, boolean visible) {}
        default void launcher(FlutterEngine engine, MainActivity activity) {}
        default void input(FlutterEngine engine) {}
        default boolean blocksBack(FlutterEngine engine) { return false; }
    }

    @Override
    public void onUserInteraction() {
        super.onUserInteraction();
        if (getApplication() instanceof EngineObserver) {
            ((EngineObserver) getApplication()).input(getFlutterEngine());
        }
    }

    // Only called before Android 13. LauncherLock and VaultUnlockActivity have a
    // callback for the others.
    @Override
    public void onBackPressed() {
        if (!blocksBack()) super.onBackPressed();
    }

    protected boolean blocksBack() {
        return getApplication() instanceof EngineObserver &&
                ((EngineObserver) getApplication()).blocksBack(getFlutterEngine());
    }

    @Override
    protected void onStart() {
        super.onStart();
        if (getApplication() instanceof EngineObserver) {
            ((EngineObserver) getApplication()).foreground(getFlutterEngine(), true);
        }
    }

    @Override
    protected void onStop() {
        if (getApplication() instanceof EngineObserver) {
            ((EngineObserver) getApplication()).foreground(getFlutterEngine(), false);
        }
        super.onStop();
    }

    @Override
    public void cleanUpFlutterEngine(@NotNull FlutterEngine flutterEngine) {
        // The misc handler captures this activity. A picker engine can outlive it.
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler(null);
        if (getApplication() instanceof EngineObserver) {
            ((EngineObserver) getApplication()).detach(flutterEngine);
        }
        super.cleanUpFlutterEngine(flutterEngine);
    }

    @Override
    public void configureFlutterEngine(@NotNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        GoogleAuthorization.addTo(flutterEngine);
        if (getApplication() instanceof EngineObserver) {
            EngineObserver observer = (EngineObserver) getApplication();
            boolean launcher = getClass() == MainActivity.class;
            observer.attach(flutterEngine, launcher);
            if (launcher) observer.launcher(flutterEngine, this);
        }
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL).setMethodCallHandler((call, result) -> {
            if ("isFirebaseTestLab".equals(call.method)) {
                result.success("true".equals(Settings.System.getString(getContentResolver(), "firebase.test.lab")));
                return;
            }
            if ("copySecret".equals(call.method)) {
                SecretClipboard.copy(this, call.<String>arguments());
                result.success(null);
                return;
            }
            if ("collectAutofillOutcomes".equals(call.method) || "recordAutofillOutcome".equals(call.method)) {
                File cache = new File(getCacheDir(), "autofill-outcomes");
                outcomeWorker.execute(() -> {
                    try {
                        int build = call.<Number>argument("build").intValue();
                        if ("collectAutofillOutcomes".equals(call.method)) {
                            result.success(AutofillOutcomes.collect(cache, build,
                                    Boolean.TRUE.equals(call.argument("enabled"))));
                        } else {
                            AutofillOutcomes.record(cache, build, call.argument("outcome"));
                            result.success(null);
                        }
                    } catch (IOException | RuntimeException ignored) {
                        result.success(null);
                    }
                });
                return;
            }
            result.notImplemented();
        });
    }
}
