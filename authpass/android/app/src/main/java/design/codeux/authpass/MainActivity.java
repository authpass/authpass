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

    @Override
    public void configureFlutterEngine(@NotNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL).setMethodCallHandler((call, result) -> {
            if ("isFirebaseTestLab".equals(call.method)) {
                result.success("true".equals(Settings.System.getString(getContentResolver(), "firebase.test.lab")));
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
