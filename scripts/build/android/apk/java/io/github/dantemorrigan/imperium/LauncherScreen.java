package io.github.dantemorrigan.imperium;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.graphics.drawable.StateListDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;

import static io.github.dantemorrigan.imperium.LauncherStrings.Key.*;

/** Front end for local game setup. Asset import/storage stays in SetupActivity. */
final class LauncherScreen {
    private static final int BACKGROUND = 0xff0f1316;
    private static final int PANEL = 0xff191f24;
    private static final int PANEL_DARK = 0xff151b20;
    private static final int LINE = 0xff383f45;
    private static final int INK = 0xfff0f3f4;
    private static final int MUTED = 0xffb7c1c8;
    private static final int AMBER = 0xfff1b556;
    private static final int READY_TINT = 0xff82edaa;
    private static final int READY_PANEL = 0xff152d21;
    private static final int READY_EDGE = 0xff4c9f69;
    private static final int ERROR = 0xffffb3a5;
    private static final int FULL = LinearLayout.LayoutParams.MATCH_PARENT;
    private static final int WRAP = LinearLayout.LayoutParams.WRAP_CONTENT;
    private static final Typeface DISPLAY = Typeface.create("sans-serif-condensed", Typeface.BOLD);
    private static final Typeface TAG = Typeface.create("monospace", Typeface.BOLD);

    private final Context context;
    private final LauncherStrings strings;
    private final ScrollView scroll;
    private final LinearLayout body;
    private final TextView readiness;
    private final TextView detail;
    private final ProgressBar activity;
    private final Button play;
    private final AssetCard generals;
    private final AssetCard zeroHour;
    private final AssetCard movies;
    private final Button launcherLanguage, gameLanguage, downloadPack, importPack;
    private final TextView archiveStatus;
    private final TextView archiveBadge;
    private final LinearLayout archivePanel;
    private final Button downloadGame, cancelDownload, manageGameFiles;
    private final LinearLayout gameFilesPanel;
    private final TextView gameFilesBadge;
    private final LinearLayout ofsPanel;
    private final TextView ofsBadge;
    private final Button ofsToggle, downloadOfs, removeOfs;

    LauncherScreen(Context context, LauncherStrings strings, Runnable start, Runnable importGenerals,
            Runnable importZeroHour, Runnable importMovies, Runnable chooseLauncherLanguage,
            Runnable chooseGameLanguage, Runnable downloadLanguageArchive, Runnable chooseLanguageArchive,
            Runnable startGameDownload, Runnable cancelGameDownload, Runnable showGameFiles,
            Runnable toggleOfsAction, Runnable startOfsDownload, Runnable removeOfsAction) {
        this.context = context;
        this.strings = strings;
        scroll = new ScrollView(context);
        scroll.setBackgroundColor(BACKGROUND);
        scroll.setFillViewport(true);
        scroll.setClipToPadding(false);

        body = column();
        body.setPadding(dp(18), dp(20), dp(18), dp(26));
        // A centered column in landscape/tablet, full width on small phones.
        final android.widget.FrameLayout middle = new android.widget.FrameLayout(context) {
            @Override protected void onMeasure(int widthSpec, int heightSpec) {
                final int contentWidth = Math.max(0,
                        Math.min(View.MeasureSpec.getSize(widthSpec), dp(620)));
                body.getLayoutParams().width = contentWidth;
                super.onMeasure(widthSpec, heightSpec);
            }
        };
        middle.addView(body, new android.widget.FrameLayout.LayoutParams(FULL, WRAP, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        scroll.addView(middle, new ScrollView.LayoutParams(FULL, WRAP));

        LinearLayout banner = column();
        banner.setPadding(dp(16), dp(16), dp(16), dp(16));
        banner.setBackground(new GridPlate());
        LinearLayout hero = row();
        hero.setGravity(Gravity.CENTER_VERTICAL);
        ImageView emblem = new ImageView(context);
        emblem.setImageDrawable(context.getApplicationInfo().loadIcon(context.getPackageManager()));
        emblem.setScaleType(ImageView.ScaleType.FIT_CENTER);
        emblem.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        hero.addView(emblem, new LinearLayout.LayoutParams(dp(62), dp(62)));
        LinearLayout brand = column();
        brand.setPadding(dp(12), 0, 0, 0);
        hero.addView(brand, new LinearLayout.LayoutParams(0, WRAP, 1));
        brand.addView(tag("COMMAND & CONQUER", AMBER));
        TextView title = text("Imperium Zero Hour", 30, INK, DISPLAY);
        title.setAccessibilityHeading(true);
        brand.addView(title);
        banner.addView(hero, new LinearLayout.LayoutParams(FULL, WRAP));
        add(banner, tag(strings.tr(LAUNCHER), MUTED), 12);
        body.addView(banner, new LinearLayout.LayoutParams(FULL, WRAP));

        LinearLayout state = column();
        state.setPadding(dp(14), dp(11), dp(14), dp(11));
        state.setBackground(plate(PANEL_DARK, LINE, 10));
        readiness = tag("", MUTED);
        readiness.setAccessibilityHeading(true);
        detail = text("", 14, MUTED, Typeface.DEFAULT);
        detail.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        activity = new ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal);
        activity.setIndeterminate(true);
        activity.setIndeterminateTintList(ColorStateList.valueOf(AMBER));
        activity.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        state.addView(readiness);
        add(state, detail, 4);
        LinearLayout.LayoutParams progressParams = new LinearLayout.LayoutParams(FULL, dp(4));
        progressParams.topMargin = dp(8);
        state.addView(activity, progressParams);
        add(body, state, 12);

        play = button(strings.tr(PLAY), start, true);
        add(body, play, 10);
        downloadGame = button(strings.tr(DOWNLOAD_GAME), startGameDownload, false);
        add(body, downloadGame, 8);
        cancelDownload = button(strings.tr(CANCEL), cancelGameDownload, false);
        add(body, cancelDownload, 8);
        gameFilesPanel = column();
        gameFilesPanel.setPadding(dp(13), dp(10), dp(13), dp(10));
        gameFilesBadge = text(strings.tr(GAME_FILES_READY), 17, READY_TINT, DISPLAY);
        gameFilesBadge.setAccessibilityHeading(true);
        gameFilesPanel.addView(gameFilesBadge);
        manageGameFiles = button(strings.tr(GAME_FILES), showGameFiles, false);
        add(gameFilesPanel, manageGameFiles, 4);
        add(body, gameFilesPanel, 8);

        TextView modsTag = tag(strings.tr(MODS_SECTION), AMBER);
        modsTag.setAccessibilityHeading(true);
        add(body, modsTag, 20);
        ofsPanel = column();
        ofsPanel.setPadding(dp(13), dp(11), dp(13), dp(11));
        ofsPanel.setBackground(plate(PANEL, LINE, 10));
        TextView ofsTitle = text(strings.tr(OFS_TITLE), 19, INK, DISPLAY);
        ofsTitle.setAccessibilityHeading(true);
        ofsPanel.addView(ofsTitle);
        ofsBadge = tag("", MUTED);
        ofsPanel.addView(ofsBadge);
        add(ofsPanel, text(strings.tr(OFS_DESC), 13, MUTED, Typeface.DEFAULT), 4);
        ofsToggle = button("", toggleOfsAction, false);
        add(ofsPanel, ofsToggle, 8);
        downloadOfs = button(strings.tr(DOWNLOAD_OFS), startOfsDownload, false);
        add(ofsPanel, downloadOfs, 8);
        removeOfs = button(strings.tr(OFS_REMOVE), removeOfsAction, false);
        add(ofsPanel, removeOfs, 8);
        add(body, ofsPanel, 8);

        TextView files = tag(strings.tr(ORIGINAL_FILES), AMBER);
        files.setAccessibilityHeading(true);
        add(body, files, 22);
        generals = asset("01", "Command & Conquer: Generals", strings.tr(GENERALS_SOURCE), importGenerals);
        zeroHour = asset("02", "Zero Hour 1.04", strings.tr(ZH_SOURCE), importZeroHour);
        movies = asset("03", strings.tr(MOVIES), strings.tr(MOVIES_SOURCE), importMovies);
        TextView footer = text(strings.tr(FOOTER), 12, MUTED, Typeface.DEFAULT);
        add(body, footer, 14);

        TextView language = tag(strings.tr(LANGUAGE_SETTINGS), AMBER);
        language.setAccessibilityHeading(true);
        add(body, language, 22);
        LinearLayout region = column();
        region.setPadding(dp(13), dp(12), dp(13), dp(12));
        region.setBackground(plate(PANEL, LINE, 10));
        region.addView(text(strings.tr(LANGUAGE_HELP), 13, MUTED, Typeface.DEFAULT));
        launcherLanguage = button("", chooseLauncherLanguage, false);
        gameLanguage = button("", chooseGameLanguage, false);
        downloadPack = button("", downloadLanguageArchive, false);
        importPack = button("", chooseLanguageArchive, false);
        archivePanel = column();
        archivePanel.setPadding(dp(10), dp(9), dp(10), dp(9));
        archiveBadge = text(strings.tr(LANGUAGE_PACK_READY), 16, READY_TINT, DISPLAY);
        archiveBadge.setAccessibilityHeading(true);
        archivePanel.addView(archiveBadge);
        archiveStatus = text("", 13, MUTED, Typeface.DEFAULT);
        add(archivePanel, archiveStatus, 2);
        add(region, launcherLanguage, 8);
        add(region, gameLanguage, 8);
        add(region, archivePanel, 8);
        add(region, downloadPack, 8);
        add(region, importPack, 8);
        add(region, text(strings.tr(PACK_VOICE_FALLBACK), 12, MUTED, Typeface.DEFAULT), 6);
        add(body, region, 9);
    }

    ScrollView view() { return scroll; }

    void revealStatus() { scroll.smoothScrollTo(0, 0); }

    void update(boolean generalsReady, boolean zhReady, boolean moviesReady,
                boolean busy, boolean starting, boolean failed, String message,
                String launcherLocale, boolean russianGame, boolean hasPack,
                boolean downloadingGame, int downloadPercent, boolean hasManagedFiles,
                boolean ofsReady, boolean ofsEnabled) {
        final boolean baseReady = generalsReady && zhReady;
        final boolean canPlay = baseReady && (!ofsEnabled || ofsReady);
        readiness.setText(strings.tr(failed ? NEEDS_ATTENTION : starting ? PREPARING
                : busy ? IN_PROGRESS : canPlay ? READY : SETUP_REQUIRED));
        readiness.setTextColor(failed ? ERROR : busy || !canPlay ? AMBER : READY_TINT);
        String shownMessage = message != null ? message
                : strings.tr(!baseReady ? SETUP_DETAIL : (ofsEnabled && !ofsReady) ? OFS_NEED_DOWNLOAD : READY_DETAIL);
        if (downloadPercent >= 0) {
            shownMessage += " " + java.text.NumberFormat.getPercentInstance(
                    context.getResources().getConfiguration().getLocales().get(0)).format(downloadPercent / 100.0);
        }
        detail.setText(shownMessage);
        activity.setVisibility(busy ? View.VISIBLE : View.GONE);
        activity.setIndeterminate(downloadPercent < 0);
        if (downloadPercent >= 0) activity.setProgress(downloadPercent);
        downloadGame.setVisibility(downloadingGame || baseReady ? View.GONE : View.VISIBLE);
        downloadGame.setEnabled(!busy && !baseReady);
        cancelDownload.setVisibility(downloadingGame ? View.VISIBLE : View.GONE);
        gameFilesPanel.setVisibility(!downloadingGame && (baseReady || hasManagedFiles) ? View.VISIBLE : View.GONE);
        gameFilesBadge.setVisibility(baseReady ? View.VISIBLE : View.GONE);
        gameFilesPanel.setBackground(plate(baseReady ? READY_PANEL : PANEL, baseReady ? READY_EDGE : LINE, 10));
        manageGameFiles.setEnabled(!busy);
        play.setEnabled(!busy && canPlay);
        play.setText(strings.tr(starting ? LAUNCHING : ofsEnabled ? PLAY_OFS : PLAY));

        ofsBadge.setText(strings.tr(ofsReady ? OFS_READY : OPTIONAL));
        ofsBadge.setTextColor(ofsReady ? READY_TINT : MUTED);
        ofsPanel.setBackground(plate(ofsEnabled && ofsReady ? READY_PANEL : PANEL,
                ofsEnabled && ofsReady ? READY_EDGE : LINE, 10));
        ofsToggle.setText(strings.tr(ofsEnabled ? OFS_ENABLED_ON : OFS_ENABLED_OFF));
        ofsToggle.setEnabled(!busy);
        downloadOfs.setVisibility(!downloadingGame && !ofsReady ? View.VISIBLE : View.GONE);
        downloadOfs.setEnabled(!busy);
        removeOfs.setVisibility(!downloadingGame && ofsReady ? View.VISIBLE : View.GONE);
        removeOfs.setEnabled(!busy);

        generals.update(strings.tr(generalsReady ? IMPORTED : REQUIRED), generalsReady ? READY_TINT : AMBER,
                !busy, strings.tr(generalsReady ? REPLACE_GENERALS : IMPORT_GENERALS));
        zeroHour.update(strings.tr(zhReady ? IMPORTED : REQUIRED), zhReady ? READY_TINT : AMBER,
                !busy, strings.tr(zhReady ? REPLACE_ZH : IMPORT_ZH));
        movies.update(strings.tr(moviesReady ? IMPORTED : OPTIONAL), moviesReady ? READY_TINT : MUTED,
                !busy && zhReady, strings.tr(moviesReady ? MORE_MOVIES : IMPORT_MOVIES));

        launcherLanguage.setEnabled(!busy);
        launcherLanguage.setText(strings.tr(CHOOSE_LAUNCHER,
                LauncherPreferences.SYSTEM.equals(launcherLocale) ? strings.tr(SYSTEM)
                        : LauncherPreferences.RU.equals(launcherLocale) ? "Русский" : "English"));
        gameLanguage.setEnabled(!busy && !ofsEnabled);
        gameLanguage.setText(strings.tr(CHOOSE_GAME, (!ofsEnabled && russianGame) ? "Русский" : "English"));
        archiveBadge.setVisibility(hasPack ? View.VISIBLE : View.GONE);
        archivePanel.setBackground(plate(hasPack ? READY_PANEL : PANEL_DARK, hasPack ? READY_EDGE : LINE, 8));
        archiveStatus.setText(strings.tr(hasPack ? GAME_PACK_READY : GAME_PACK_NONE));
        downloadPack.setText(strings.tr(DOWNLOAD_PACK));
        downloadPack.setVisibility(hasPack ? View.GONE : View.VISIBLE);
        downloadPack.setEnabled(!busy);
        importPack.setText(strings.tr(hasPack ? REPLACE_PACK : IMPORT_PACK));
        importPack.setEnabled(!busy);
    }

    private AssetCard asset(String index, String name, String description, Runnable pick) {
        LinearLayout card = column();
        card.setPadding(dp(13), dp(11), dp(13), dp(11));
        card.setBackground(plate(PANEL, LINE, 10));
        LinearLayout header = row();
        header.setGravity(Gravity.CENTER_VERTICAL);
        TextView id = tag(index, AMBER);
        id.setGravity(Gravity.CENTER);
        id.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        id.setBackground(plate(0xff302922, 0xff6a5237, 6));
        header.addView(id, new LinearLayout.LayoutParams(dp(34), dp(32)));
        LinearLayout title = column();
        title.setPadding(dp(10), 0, 0, 0);
        header.addView(title, new LinearLayout.LayoutParams(0, WRAP, 1));
        TextView heading = text(name, 19, INK, DISPLAY);
        heading.setAccessibilityHeading(true);
        title.addView(heading);
        TextView badge = tag("", MUTED);
        title.addView(badge);
        card.addView(header, new LinearLayout.LayoutParams(FULL, WRAP));
        add(card, text(description, 13, MUTED, Typeface.DEFAULT), 6);
        Button action = button("", pick, false);
        add(card, action, 8);
        add(body, card, 9);
        return new AssetCard(badge, action);
    }

    private static final class AssetCard {
        private final TextView badge;
        private final Button action;
        AssetCard(TextView badge, Button action) { this.badge = badge; this.action = action; }
        void update(String state, int color, boolean enabled, String label) {
            badge.setText(state);
            badge.setTextColor(color);
            action.setText(label);
            action.setEnabled(enabled);
        }
    }

    private TextView tag(String value, int color) {
        TextView view = text(value, 11, color, TAG);
        view.setLetterSpacing(.08f);
        return view;
    }

    private TextView text(String value, int sp, int color, Typeface face) {
        TextView view = new TextView(context);
        view.setText(value);
        view.setTextSize(sp);
        view.setTypeface(face);
        view.setTextColor(color);
        view.setLineSpacing(dp(2), 1f);
        return view;
    }

    private Button button(String label, Runnable tapped, boolean primary) {
        Button button = new Button(context);
        button.setText(label);
        button.setTextSize(primary ? 19 : 16);
        button.setTypeface(DISPLAY);
        button.setAllCaps(false);
        button.setLetterSpacing(.02f);
        button.setGravity(Gravity.CENTER);
        button.setMinHeight(dp(primary ? 56 : 48));
        button.setMinimumHeight(dp(primary ? 56 : 48));
        button.setPadding(dp(12), dp(8), dp(12), dp(8));
        button.setBackgroundTintList(null);
        button.setStateListAnimator(null);
        button.setTextColor(new ColorStateList(
                new int[][]{{-android.R.attr.state_enabled}, {}},
                new int[]{0xffa0aab2, primary ? 0xff201708 : INK}));
        StateListDrawable faces = new StateListDrawable();
        faces.addState(new int[]{-android.R.attr.state_enabled}, plate(0xff232a30, LINE, 7));
        faces.addState(new int[]{android.R.attr.state_focused}, plate(primary ? 0xffffc775 : 0xff303840, AMBER, 7));
        faces.addState(new int[]{}, plate(primary ? AMBER : 0xff293138, primary ? AMBER : 0xff505960, 7));
        button.setBackground(new RippleDrawable(ColorStateList.valueOf(primary ? 0x4016181c : 0x50f1b556),
                faces, plate(Color.WHITE, Color.WHITE, 7)));
        button.setOnClickListener(v -> tapped.run());
        return button;
    }

    private LinearLayout column() {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        return layout;
    }

    private LinearLayout row() {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.HORIZONTAL);
        return layout;
    }

    private void add(LinearLayout parent, View child, int gap) {
        LinearLayout.LayoutParams slot = new LinearLayout.LayoutParams(FULL, WRAP);
        slot.topMargin = dp(gap);
        parent.addView(child, slot);
    }

    private int dp(float value) { return Math.round(value * context.getResources().getDisplayMetrics().density); }

    private GradientDrawable plate(int fill, int edge, int radius) {
        GradientDrawable background = new GradientDrawable();
        background.setColor(fill);
        background.setCornerRadius(dp(radius));
        background.setStroke(dp(1), edge);
        return background;
    }

    private final class GridPlate extends Drawable {
        private final Paint pen = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final GradientDrawable base = new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{0xff2a3339, 0xff151b20});
        GridPlate() {
            base.setCornerRadius(dp(10));
            base.setStroke(dp(1), 0xff596066);
        }

        @Override public void draw(Canvas canvas) {
            Rect bounds = getBounds();
            base.setBounds(bounds);
            base.draw(canvas);
            canvas.save();
            canvas.clipRect(bounds.left + dp(11), bounds.top + dp(5), bounds.right - dp(11), bounds.bottom - dp(5));
            int step = Math.max(dp(17), 1);
            pen.setStrokeWidth(Math.max(dp(1), 1));
            pen.setColor(0x235b7686);
            for (int x = bounds.right - step; x > bounds.centerX(); x -= step)
                canvas.drawLine(x, bounds.top, x, bounds.bottom, pen);
            for (int y = bounds.top + step; y < bounds.bottom; y += step)
                canvas.drawLine(bounds.centerX(), y, bounds.right, y, pen);
            pen.setColor(AMBER);
            canvas.drawLine(bounds.left + dp(11), bounds.bottom - dp(5),
                    bounds.left + dp(58), bounds.bottom - dp(5), pen);
            canvas.restore();
        }

        @Override public void setAlpha(int alpha) { base.setAlpha(alpha); pen.setAlpha(alpha); }
        @Override public void setColorFilter(ColorFilter filter) { base.setColorFilter(filter); pen.setColorFilter(filter); }
        @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
    }
}
