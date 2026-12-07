package io.github.dantemorrigan.imperium;

import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.system.ErrnoException;
import android.system.Os;
import java.io.File;
import org.libsdl.app.SDLActivity;

public final class GameActivity extends SDLActivity {
    @Override public void onCreate(Bundle state) {
        try {
            Os.setenv("HOME", getFilesDir().getAbsolutePath(), true);
            Os.setenv("XDG_DATA_HOME", getFilesDir().getAbsolutePath(), true);
            Os.setenv("XDG_CACHE_HOME", getCacheDir().getAbsolutePath(), true);
            Os.setenv("DXVK_STATE_CACHE_PATH", getCacheDir().getAbsolutePath(), true);
            Os.setenv("DXVK_LOG_PATH", getCacheDir().getAbsolutePath(), true);
            Os.setenv("DXVK_WSI_DRIVER", "SDL3", true);
            Os.setenv("DXVK_LOG_LEVEL", "warn", true);
            File qaDir = getExternalFilesDir(null);
            if (qaDir != null) {
                File trace = new File(qaDir, "match-start-qa.log");
                try (java.io.FileOutputStream out = new java.io.FileOutputStream(trace)) {
                    out.write("GameActivity opened\n".getBytes(java.nio.charset.StandardCharsets.UTF_8));
                } catch (java.io.IOException e) {
                    android.util.Log.w("Imperium", "Could not initialize match trace");
                }
                Os.setenv("IMPERIUM_MATCH_TRACE", trace.getAbsolutePath(), true);
            }
            Os.setenv("DXVK_CONFIG", "d3d9.deferSurfaceCreation = True; d3d9.countLosableResources = False; d3d9.forceSamplerTypeSpecConstants = False", true);
            Os.setenv("GX_BUNDLE_FONTS", new File(getFilesDir(), "fonts").getAbsolutePath(), true);
        } catch (ErrnoException e) {
            android.util.Log.e("Imperium", "Could not set private runtime paths", e);
        }
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        enterImmersiveMode();
    }

    private void enterImmersiveMode() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController controls = getWindow().getInsetsController();
            if (controls != null) {
                controls.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                controls.hide(WindowInsets.Type.systemBars());
                return;
            }
        }
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION);
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        android.util.Log.i("Imperium", "Window focus: " + hasFocus);
        if (hasFocus) enterImmersiveMode();
    }

    @Override protected void onPause() {
        android.util.Log.i("Imperium", "Activity paused");
        super.onPause();
    }

    @Override protected void onResume() {
        super.onResume();
        android.util.Log.i("Imperium", "Activity resumed");
    }

    @Override public void setOrientationBis(int w, int h, boolean resizable, String hint) {
        // The manifest owns this activity's orientation. Re-requesting it
        // while the first native surface is created can replace that surface.
    }

    @Override protected String[] getLibraries() {
        return new String[] {"SDL3", "dxvk_d3d9", "dxvk_d3d8", "main"};
    }

    @Override protected String[] getArguments() {
        File root = getFilesDir();
        return new String[] {"-quickstart", "-nologo", "-setCwd", root.getAbsolutePath(),
            "-generalsAssetPath", new File(root, "Generals").getAbsolutePath(),
            "-assetPath", new File(root, "GeneralsZH").getAbsolutePath()};
    }
}
