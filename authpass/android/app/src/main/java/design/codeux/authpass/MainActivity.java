package design.codeux.authpass;

import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.os.PersistableBundle;
import android.provider.Settings;

import org.jetbrains.annotations.NotNull;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import io.flutter.embedding.android.FlutterFragmentActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterFragmentActivity {
    private static final String CHANNEL = "app.authpass/misc";
    private static final Logger logger = LoggerFactory.getLogger(MainActivity.class);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Intent intent = getIntent();
        logger.debug("onCreate " + intent);
        if (getIntent() != null) {
            logger.debug("onCreate Intent extras: " + getIntent().getExtras());
        }
    }

    @Override
    public void configureFlutterEngine(@NotNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL).setMethodCallHandler((call, result) -> {
            if ("isFirebaseTestLab".equals(call.method)) {
                result.success("true".equals(Settings.System.getString(getContentResolver(), "firebase.test.lab")));
                return;
            }
            if ("copySensitiveText".equals(call.method)) {
                final String text = call.argument("text");
                if (text == null) {
                    result.error("invalid_argument", "text is required", null);
                    return;
                }
                try {
                    copySensitiveText(text);
                    result.success(null);
                } catch (RuntimeException e) {
                    result.error("copy_failed", e.getMessage(), null);
                }
                return;
            }
            result.notImplemented();
        });
    }

    /**
     * Copies text to the clipboard, flagged as sensitive: Android 13 and later show no preview of it and
     * keyboards do not keep it in their clipboard history. Earlier versions ignore the flag.
     */
    private void copySensitiveText(String text) {
        final ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        final ClipData clip = ClipData.newPlainText("", text);
        final PersistableBundle extras = new PersistableBundle();
        extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true);
        clip.getDescription().setExtras(extras);
        clipboard.setPrimaryClip(clip);
    }
}
