package io.github.dantemorrigan.imperium;

import android.content.Context;
import android.graphics.Insets;
import android.os.Build;
import android.os.Bundle;
import android.view.DisplayCutout;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsAnimation;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.system.ErrnoException;
import android.system.Os;
import java.io.File;
import java.util.List;
import org.libsdl.app.SDLActivity;
import org.libsdl.app.SDLSurface;

public final class GameActivity extends SDLActivity {
    private final int[] layoutPosition = new int[2];
    private int textInputBottom = -1;
    private boolean keyboardWasVisible;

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
        configureKeyboardInsets();
    }

    private void configureKeyboardInsets() {
        if (mLayout == null || mSurface == null) return;
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN);
            return;
        }

        // Panning the SurfaceView keeps its native render and touch dimensions stable.
        getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING);
        mLayout.setOnApplyWindowInsetsListener((view, insets) -> {
            keyboardWasVisible |= insets.isVisible(WindowInsets.Type.ime());
            updateKeyboardPan(insets);
            return insets;
        });
        mLayout.setWindowInsetsAnimationCallback(new WindowInsetsAnimation.Callback(
            WindowInsetsAnimation.Callback.DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
            @Override public WindowInsets onProgress(WindowInsets insets,
                List<WindowInsetsAnimation> runningAnimations) {
                updateKeyboardPan(insets);
                return insets;
            }

            @Override public void onEnd(WindowInsetsAnimation animation) {
                if ((animation.getTypeMask() & WindowInsets.Type.ime()) == 0) return;
                WindowInsets insets = mLayout.getRootWindowInsets();
                if (insets != null && keyboardWasVisible && !insets.isVisible(WindowInsets.Type.ime())) {
                    keyboardWasVisible = false;
                    if (textInputBottom >= 0) SDLActivity.onNativeKeyboardFocusLost();
                }
            }
        });
        mLayout.requestApplyInsets();
    }

    // Called by the engine before showing the keyboard and when the focused field moves.
    public void setGameTextInputBottom(int bottom) {
        runOnUiThread(() -> {
            textInputBottom = bottom;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && mLayout != null) {
                updateKeyboardPan(mLayout.getRootWindowInsets());
            }
        });
    }

    private void updateKeyboardPan(WindowInsets insets) {
        if (mSurface == null) return;
        int pan = 0;
        if (insets != null && textInputBottom >= 0) {
            Insets ime = insets.getInsets(WindowInsets.Type.ime());
            if (ime.bottom > 0) {
                mLayout.getLocationInWindow(layoutPosition);
                int gap = Math.round(12 * getResources().getDisplayMetrics().density);
                int fieldBottom = layoutPosition[1] + mSurface.getTop() + textInputBottom;
                int keyboardTop = getWindow().getDecorView().getHeight() - ime.bottom;
                pan = Math.max(0, fieldBottom + gap - keyboardTop);
            }
        }
        mSurface.setTranslationY(-pan);
    }

    @Override public void onBackPressed() {
        if (mBrokenLibraries) {
            super.onBackPressed();
            return;
        }
        WindowInsets insets = mLayout == null ? null : mLayout.getRootWindowInsets();
        boolean imeVisible = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && insets != null
            && insets.isVisible(WindowInsets.Type.ime());
        if (textInputBottom >= 0 || imeVisible) {
            // Some IMEs let Back reach the Activity after handling it themselves.
            SDLActivity.onNativeKeyboardFocusLost();
            return;
        }
        // Android's Back gesture doesn't necessarily produce a key event.
        // Send the same SDL Back key as hardware; the running match handles
        // it in the engine's own menu rather than destroying the Activity.
        SDLActivity.onNativeKeyDown(KeyEvent.KEYCODE_BACK);
        SDLActivity.onNativeKeyUp(KeyEvent.KEYCODE_BACK);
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

    @Override protected SDLSurface createSDLSurface(Context context) {
        return new SDLSurface(context) {
            @Override public WindowInsets onApplyWindowInsets(View view, WindowInsets insets) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    // Gesture regions remain present with hidden system bars.
                    // The fullscreen picture only needs the physical cutout.
                    DisplayCutout cutout = insets.getDisplayCutout();
                    if (cutout == null) {
                        SDLActivity.onNativeInsetsChanged(0, 0, 0, 0);
                    } else {
                        SDLActivity.onNativeInsetsChanged(cutout.getSafeInsetLeft(), cutout.getSafeInsetRight(),
                            cutout.getSafeInsetTop(), cutout.getSafeInsetBottom());
                    }
                }
                return insets;
            }
        };
    }

    @Override protected String[] getLibraries() {
        return new String[] {"SDL3", "dxvk_d3d9", "dxvk_d3d8", "main"};
    }

    @Override protected String[] getArguments() {
        File root = getFilesDir();
        LauncherPreferences preferences = new LauncherPreferences(this);
        java.util.List<String> arguments = new java.util.ArrayList<>();
        java.util.Collections.addAll(arguments, "-setCwd", root.getAbsolutePath(),
                "-generalsAssetPath", preferences.gameFolder("Generals").getAbsolutePath(),
                "-assetPath", preferences.gameFolder("GeneralsZH").getAbsolutePath());
        if (preferences.ofsEnabled() && preferences.hasValidOFS()) {
            // Operation Firestorm Alpha 0.3.18 is English-only; omit vanilla Russian pack so mod strings/audio stay intact.
            arguments.add("-mod");
            arguments.add(preferences.ofsFolder().getAbsolutePath());
        } else if (preferences.russianGame()) {
            arguments.add("-imperium-language-pack");
            arguments.add(preferences.languageArchive().getAbsolutePath());
        }
        preferences.controlProfile().appendArguments(arguments);
        return arguments.toArray(new String[0]);
    }
}
