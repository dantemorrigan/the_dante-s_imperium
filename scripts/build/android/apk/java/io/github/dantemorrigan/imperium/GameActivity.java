package io.github.dantemorrigan.imperium;

import android.os.Bundle;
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
            Os.setenv("GX_BUNDLE_FONTS", new File(getFilesDir(), "fonts").getAbsolutePath(), true);
        } catch (ErrnoException e) {
            android.util.Log.e("Imperium", "Could not set private runtime paths", e);
        }
        super.onCreate(state);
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
