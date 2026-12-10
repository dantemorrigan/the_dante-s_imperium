package io.github.dantemorrigan.imperium;

import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.animation.ValueAnimator;
import android.os.Build;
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
    private final Typeface display;
    private final Typeface sans;
    private final Typeface bold;
    private final Typeface mono;
    private final LinearLayout banner, status, filesSection, languageSection, dashboard, wizardHeader, navigation;
    private final LinearLayout primaryColumn, secondaryColumn, faqContent, settingsHeader;
    private final TextView stepCounter, stepTitle, stepHint, filesChip, packChip, modChip, heroTag;
    private final Button next, previous, skip, fullscreen;
    private final View[] stepMarks = new View[6];
    private int page = -1;
    private boolean baseReady, hasPack, ofsReady, busy;
    static final int LANGUAGE = 0, WELCOME = 1, FILES = 2, RUSSIAN = 3, FIRESTORM = 4, FINISH = 5,
            HOME = 6, SETTINGS = 7, FAQ_PAGE = 8;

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
    private final TextView ofsBadge, ofsTitle, ofsDescription;
    private final Button ofsToggle, downloadOfs, removeOfs;

    LauncherScreen(Context context, LauncherStrings strings, Runnable start, Runnable importGenerals,
            Runnable importZeroHour, Runnable importMovies, Runnable chooseLauncherLanguage,
            Runnable chooseGameLanguage, Runnable downloadLanguageArchive, Runnable chooseLanguageArchive,
            Runnable startGameDownload, Runnable cancelGameDownload, Runnable showGameFiles,
            Runnable toggleOfsAction, Runnable startOfsDownload, Runnable removeOfsAction,
            Runnable removePackAction, Runnable toggleFullscreen, java.util.function.IntConsumer navigate) {
        this.context = context;
        this.strings = strings;
        display = font("RussoOne-Regular.ttf", Typeface.create("sans-serif-condensed", Typeface.BOLD));
        sans = font("arial.ttf", Typeface.DEFAULT);
        bold = font("arialbold.ttf", Typeface.DEFAULT_BOLD);
        mono = font("couriernew.ttf", Typeface.MONOSPACE);
        scroll = new ScrollView(context);
        scroll.setBackgroundColor(BACKGROUND);
        scroll.setFillViewport(true);
        scroll.setClipToPadding(false);

        body = column();
        body.setPadding(dp(18), dp(20), dp(18), dp(28));
        dashboard = column();
        primaryColumn = column();
        secondaryColumn = column();
        dashboard.addView(primaryColumn);
        dashboard.addView(secondaryColumn);

        final android.widget.FrameLayout middle = new android.widget.FrameLayout(context) {
            @Override protected void onMeasure(int widthSpec, int heightSpec) {
                int available = View.MeasureSpec.getSize(widthSpec);
                boolean wide = page == HOME && available >= dp(720);
                body.getLayoutParams().width = Math.min(available, dp(wide ? 1060 : 660));
                int orientation = wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL;
                if (dashboard.getOrientation() != orientation || primaryColumn.getLayoutParams().width == WRAP) {
                    dashboard.setOrientation(orientation);
                    primaryColumn.setLayoutParams(new LinearLayout.LayoutParams(wide ? 0 : FULL, WRAP, wide ? 1f : 0f));
                    LinearLayout.LayoutParams secondary = new LinearLayout.LayoutParams(wide ? 0 : FULL, WRAP, wide ? 0.62f : 0f);
                    secondary.leftMargin = wide ? dp(14) : 0;
                    secondary.topMargin = wide ? 0 : dp(14);
                    secondaryColumn.setLayoutParams(secondary);
                }
                super.onMeasure(widthSpec, heightSpec);
            }
        };
        middle.addView(body, new android.widget.FrameLayout.LayoutParams(FULL, WRAP, Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        scroll.addView(middle, new ScrollView.LayoutParams(FULL, WRAP));

        banner = column();
        banner.setPadding(dp(19), dp(20), dp(19), dp(22));
        banner.setBackground(new GridPlate());
        LinearLayout hero = row();
        hero.setGravity(Gravity.CENTER_VERTICAL);
        ImageView emblem = new ImageView(context);
        emblem.setImageDrawable(context.getApplicationInfo().loadIcon(context.getPackageManager()));
        emblem.setScaleType(ImageView.ScaleType.FIT_CENTER);
        emblem.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        hero.addView(emblem, new LinearLayout.LayoutParams(dp(54), dp(54)));
        LinearLayout brand = column();
        brand.setPadding(dp(12), 0, 0, 0);
        hero.addView(brand, new LinearLayout.LayoutParams(0, WRAP, 1));
        brand.addView(tag("COMMAND & CONQUER", AMBER));
        TextView title = text("Imperium Zero\u00a0Hour", 29, INK, display);
        title.setAccessibilityHeading(true);
        title.setContentDescription("Imperium Zero Hour");
        brand.addView(title);
        banner.addView(hero, new LinearLayout.LayoutParams(FULL, WRAP));
        heroTag = tag(strings.tr(FIELD_CONSOLE), MUTED);
        add(banner, heroTag, 12);

        status = column();
        status.setPadding(dp(14), dp(11), dp(14), dp(11));
        status.setBackground(plate(PANEL_DARK, LINE, 10));
        readiness = tag("", MUTED);
        readiness.setAccessibilityHeading(true);
        detail = text("", 15, MUTED, sans);
        detail.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        activity = new ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal);
        activity.setIndeterminate(true);
        activity.setProgressTintList(ColorStateList.valueOf(AMBER));
        activity.setIndeterminateTintList(ColorStateList.valueOf(AMBER));
        activity.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        status.addView(readiness);
        add(status, detail, 4);
        LinearLayout.LayoutParams progressParams = new LinearLayout.LayoutParams(FULL, dp(4));
        progressParams.topMargin = dp(8);
        status.addView(activity, progressParams);
        cancelDownload = button(strings.tr(CANCEL), cancelGameDownload, false);
        add(status, cancelDownload, 8);

        play = button(strings.tr(PLAY), start, true);
        downloadGame = button(strings.tr(DOWNLOAD_GAME), startGameDownload, true);
        gameFilesPanel = column();
        gameFilesPanel.setPadding(dp(13), dp(10), dp(13), dp(10));
        gameFilesBadge = text(strings.tr(GAME_FILES_READY), 17, READY_TINT, bold);
        gameFilesBadge.setAccessibilityHeading(true);
        gameFilesPanel.addView(gameFilesBadge);
        manageGameFiles = button(strings.tr(VERIFY_FILES), showGameFiles, false);
        add(gameFilesPanel, manageGameFiles, 4);

        ofsPanel = panel();
        ofsTitle = text(strings.tr(OFS_TITLE), 23, INK, display);
        ofsTitle.setAccessibilityHeading(true);
        ofsPanel.addView(ofsTitle);
        ofsBadge = tag("", MUTED);
        add(ofsPanel, ofsBadge, 5);
        ofsDescription = text(strings.tr(SETUP_OFS_HINT), 15, MUTED, sans);
        add(ofsPanel, ofsDescription, 7);
        ofsToggle = button("", toggleOfsAction, false);
        add(ofsPanel, ofsToggle, 10);
        downloadOfs = button(strings.tr(DOWNLOAD_OFS), startOfsDownload, true);
        add(ofsPanel, downloadOfs, 8);
        removeOfs = button(strings.tr(OFS_REMOVE), removeOfsAction, false);
        add(ofsPanel, removeOfs, 8);

        filesSection = column();
        add(filesSection, downloadGame, 0);
        add(filesSection, gameFilesPanel, 8);
        generals = asset(filesSection, "01", "Command & Conquer: Generals", strings.tr(GENERALS_SOURCE), importGenerals);
        zeroHour = asset(filesSection, "02", "Zero Hour 1.04", strings.tr(ZH_SOURCE), importZeroHour);
        movies = asset(filesSection, "03", strings.tr(MOVIES), strings.tr(MOVIES_SOURCE), importMovies);
        add(filesSection, text(strings.tr(FOOTER), 13, MUTED, sans), 12);

        languageSection = panel();
        launcherLanguage = button("", chooseLauncherLanguage, false);
        gameLanguage = button("", chooseGameLanguage, false);
        downloadPack = button("", downloadLanguageArchive, true);
        importPack = button("", chooseLanguageArchive, false);
        archivePanel = column();
        archivePanel.setPadding(dp(10), dp(9), dp(10), dp(9));
        archiveBadge = text(strings.tr(LANGUAGE_PACK_READY), 16, READY_TINT, bold);
        archiveBadge.setAccessibilityHeading(true);
        archivePanel.addView(archiveBadge);
        archiveStatus = text("", 14, MUTED, sans);
        add(archivePanel, archiveStatus, 2);
        add(languageSection, archivePanel, 0);
        add(languageSection, downloadPack, 8);
        add(languageSection, importPack, 8);
        add(languageSection, gameLanguage, 8);
        Button removePack = button(strings.tr(REMOVE_PACK), removePackAction, false);
        add(languageSection, removePack, 8);
        add(languageSection, text(strings.tr(PACK_VOICE_FALLBACK), 13, MUTED, sans), 7);
        packRemoval = removePack;

        wizardHeader = panel();
        stepCounter = tag("", AMBER);
        stepTitle = text("", 25, INK, display);
        stepTitle.setAccessibilityHeading(true);
        stepHint = text("", 16, MUTED, sans);
        wizardHeader.addView(stepCounter);
        LinearLayout marks = row();
        marks.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        for (int i = 0; i < stepMarks.length; i++) {
            View mark = new View(context);
            stepMarks[i] = mark;
            LinearLayout.LayoutParams slot = new LinearLayout.LayoutParams(0, dp(3), 1f);
            if (i != 0) slot.leftMargin = dp(5);
            marks.addView(mark, slot);
        }
        add(wizardHeader, marks, 8);
        add(wizardHeader, stepTitle, 9);
        add(wizardHeader, stepHint, 8);

        navigation = column();
        next = button("", () -> navigate.accept(Math.min(HOME, page + 1)), true);
        previous = button(strings.tr(PREVIOUS_STEP), () -> navigate.accept(page - 1), false);
        skip = button(strings.tr(SKIP_STEP), () -> navigate.accept(page + 1), false);
        add(navigation, next, 0);
        add(navigation, skip, 7);
        add(navigation, previous, 7);

        primaryColumn.addView(play, new LinearLayout.LayoutParams(FULL, WRAP));
        add(primaryColumn, status, 10);
        filesChip = chip(secondaryColumn);
        packChip = chip(secondaryColumn);
        modChip = chip(secondaryColumn);
        add(secondaryColumn, button(strings.tr(OPEN_SETTINGS), () -> navigate.accept(SETTINGS), false), 12);
        add(secondaryColumn, button(strings.tr(FAQ), () -> navigate.accept(FAQ_PAGE), false), 7);

        settingsHeader = panel();
        add(settingsHeader, heading(OPEN_SETTINGS), 0);
        add(settingsHeader, button(strings.tr(RETURN_HOME), () -> navigate.accept(HOME), false), 8);
        add(settingsHeader, button(strings.tr(REPLAY_SETUP), () -> navigate.accept(LANGUAGE), false), 8);
        add(settingsHeader, button(strings.tr(FAQ), () -> navigate.accept(FAQ_PAGE), false), 8);
        fullscreen = button("", toggleFullscreen, false);
        add(settingsHeader, fullscreen, 8);
        welcomeFaq = button(strings.tr(FAQ), () -> navigate.accept(FAQ_PAGE), false);

        faqContent = panel();
        add(faqContent, button(strings.tr(PREVIOUS_STEP), () -> navigate.accept(-1), false), 0);
        add(faqContent, heading(FAQ), 14);
        add(faqContent, text(strings.tr(FAQ_INTRO), 16, MUTED, sans), 8);
        add(faqContent, heading(FAQ_NETWORK), 14);
        add(faqContent, text(strings.tr(FAQ_LAN), 15, MUTED, sans), 6);
        add(faqContent, text(strings.tr(FAQ_DIRECT), 15, MUTED, sans), 8);
        add(faqContent, text(strings.tr(FAQ_CGNAT), 15, MUTED, sans), 8);
        add(faqContent, heading(FAQ_CREDITS), 17);
        link("Imperium · GitHub", "https://github.com/dantemorrigan/the_dante-s_imperium");
        link("GeneralsX", "https://github.com/fbraz3/GeneralsX");
        link("TheSuperHackers", "https://github.com/TheSuperHackers/GeneralsGameCode");
        link(strings.tr(LINK_EA), "https://github.com/electronicarts/CnC_Generals_Zero_Hour");
        link("Generals Online", "https://www.generals.online/");
        link("Operation Firestorm · ModDB", "https://www.moddb.com/mods/operation-firestorm");
    }

    private final Button packRemoval, welcomeFaq;

    private Typeface font(String name, Typeface fallback) {
        try {
            return Typeface.createFromAsset(context.getAssets(), "fonts/" + name);
        } catch (RuntimeException missing) {
            return fallback;
        }
    }

    private LinearLayout panel() {
        LinearLayout section = column();
        section.setPadding(dp(15), dp(13), dp(15), dp(15));
        section.setBackground(plate(PANEL, LINE, 12));
        return section;
    }

    private TextView chip(LinearLayout parent) {
        TextView result = text("", 15, MUTED, bold);
        result.setPadding(dp(11), dp(9), dp(11), dp(9));
        add(parent, result, 5);
        return result;
    }

    private void updateChip(TextView chip, LauncherStrings.Key label, boolean ready) {
        chip.setText((ready ? "✓  " : "○  ") + strings.tr(label));
        chip.setTextColor(ready ? READY_TINT : MUTED);
        chip.setBackground(plate(ready ? READY_PANEL : PANEL, ready ? READY_EDGE : LINE, 8));
    }

    private TextView heading(LauncherStrings.Key label) {
        TextView title = text(strings.tr(label), 20, INK, display);
        title.setAccessibilityHeading(true);
        return title;
    }

    private void link(String label, String url) {
        add(faqContent, button(label, () -> {
            try {
                context.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
            } catch (android.content.ActivityNotFoundException missingBrowser) {
                android.widget.Toast.makeText(context, url, android.widget.Toast.LENGTH_LONG).show();
            }
        }, false), 7);
    }

    private void place(LinearLayout to, View view, int gap) {
        if (view.getParent() instanceof android.view.ViewGroup) {
            ((android.view.ViewGroup) view.getParent()).removeView(view);
        }
        add(to, view, gap);
    }

    void show(int destination, boolean animate) {
        if (page == destination) return;
        page = destination;
        scroll.scrollTo(0, 0);
        body.removeAllViews();
        add(body, banner, 0);
        if (page == HOME) {
            place(primaryColumn, status, 10);
            add(body, dashboard, 14);
            if (animate && (Build.VERSION.SDK_INT < 26 || ValueAnimator.areAnimatorsEnabled())) {
                dashboard.animate().cancel();
                dashboard.setAlpha(0f);
                dashboard.setTranslationY(dp(8));
                dashboard.animate().alpha(1f).translationY(0).setDuration(220).start();
            }
        } else if (page == SETTINGS) {
            add(body, settingsHeader, 12);
            place(body, status, 12);
            place(body, launcherLanguage, 10);
            add(body, heading(ORIGINAL_FILES), 15);
            add(body, filesSection, 8);
            add(body, heading(LANGUAGE_SETTINGS), 15);
            add(body, languageSection, 8);
            add(body, ofsPanel, 12);
        } else if (page == FAQ_PAGE) {
            add(body, faqContent, 12);
        } else {
            LauncherStrings.Key[] headings = {LAUNCHER_LANGUAGE, SETUP_WELCOME, ORIGINAL_FILES, SETUP_RU_TITLE,
                    OFS_TITLE, SETUP_DONE_TITLE};
            LauncherStrings.Key[] hints = {SETUP_LANG_HINT, SETUP_WELCOME_DESC, SETUP_FILES_HINT,
                    SETUP_RU_HINT, SETUP_OFS_HINT, SETUP_DONE_HINT};
            stepCounter.setText(strings.tr(SETUP_STEP, page + 1));
            for (int i = 0; i < stepMarks.length; i++) {
                int fill = i < page ? READY_EDGE : i == page ? AMBER : LINE;
                stepMarks[i].setBackground(plate(fill, fill, 4));
            }
            stepTitle.setText(strings.tr(headings[page]));
            stepHint.setText(strings.tr(hints[page]));
            add(body, wizardHeader, 12);
            if (page == LANGUAGE) place(body, launcherLanguage, 12);
            if (page == WELCOME) {
                add(body, text(strings.tr(SETUP_WELCOME_HINT), 15, MUTED, sans), 12);
                add(body, welcomeFaq, 8);
            }
            if (page >= FILES && page <= FIRESTORM) {
                place(body, status, 12);
                add(body, page == FILES ? filesSection : page == RUSSIAN ? languageSection : ofsPanel, 8);
            }
            add(body, navigation, 14);
        }
        updateNavigation();
        body.requestLayout();
    }

    private void updateNavigation() {
        if (page < LANGUAGE || page > FINISH) return;
        next.setText(strings.tr(page == FINISH ? FINISH_SETUP : NEXT_STEP));
        next.setVisibility((page == RUSSIAN && !hasPack || page == FIRESTORM && !ofsReady) ? View.GONE : View.VISIBLE);
        next.setEnabled(!busy && (page != FILES && page != FINISH || baseReady));
        previous.setVisibility(page == LANGUAGE ? View.GONE : View.VISIBLE);
        previous.setEnabled(!busy);
        skip.setVisibility((page == RUSSIAN && !hasPack || page == FIRESTORM && !ofsReady) ? View.VISIBLE : View.GONE);
        skip.setEnabled(!busy);
    }

    void setFullscreen(boolean enabled) {
        fullscreen.setText(strings.tr(enabled ? FULLSCREEN_OFF : FULLSCREEN_ON));
    }

    ScrollView view() { return scroll; }

    void revealStatus() { scroll.smoothScrollTo(0, 0); }

    void update(boolean generalsReady, boolean zhReady, boolean moviesReady,
                boolean busy, boolean starting, boolean failed, String message,
                String launcherLocale, boolean russianGame, boolean hasPack,
                boolean downloadingGame, int downloadPercent, boolean hasManagedFiles,
                boolean ofsReady, boolean ofsEnabled) {
        this.baseReady = generalsReady && zhReady;
        this.hasPack = hasPack;
        this.ofsReady = ofsReady;
        this.busy = busy;
        final boolean canPlay = baseReady && (!ofsEnabled || ofsReady);
        readiness.setText(strings.tr(failed ? NEEDS_ATTENTION : starting ? PREPARING
                : busy ? IN_PROGRESS : canPlay ? READY : SETUP_REQUIRED));
        heroTag.setText(strings.tr(page == HOME && canPlay ? MISSION_READY : FIELD_CONSOLE));
        readiness.setTextColor(failed ? ERROR : busy || !canPlay ? AMBER : READY_TINT);
        String shownMessage = message != null ? message
                : strings.tr(!baseReady ? SETUP_DETAIL : (ofsEnabled && !ofsReady) ? OFS_NEED_DOWNLOAD : READY_DETAIL);
        if (downloadPercent >= 0) {
            shownMessage += " " + java.text.NumberFormat.getPercentInstance(
                    context.getResources().getConfiguration().getLocales().get(0)).format(downloadPercent / 100.0);
        }
        status.setVisibility((page == RUSSIAN || page == FIRESTORM) && !busy && message == null
                ? View.GONE : View.VISIBLE);
        detail.setText(shownMessage);
        activity.setVisibility(busy ? View.VISIBLE : View.GONE);
        activity.setIndeterminate(downloadPercent < 0);
        if (downloadPercent >= 0) activity.setProgress(downloadPercent);
        downloadGame.setVisibility(downloadingGame || baseReady ? View.GONE : View.VISIBLE);
        downloadGame.setEnabled(!busy && !baseReady);
        cancelDownload.setVisibility(downloadingGame ? View.VISIBLE : View.GONE);
        gameFilesPanel.setVisibility(!downloadingGame && (baseReady || hasManagedFiles || page == SETTINGS) ? View.VISIBLE : View.GONE);
        gameFilesBadge.setVisibility(baseReady ? View.VISIBLE : View.GONE);
        gameFilesPanel.setBackground(plate(baseReady ? READY_PANEL : PANEL, baseReady ? READY_EDGE : LINE, 10));
        manageGameFiles.setEnabled(!busy);
        play.setEnabled(!busy && canPlay);
        play.setText(strings.tr(starting ? LAUNCHING : ofsEnabled ? PLAY_OFS : PLAY));

        ofsTitle.setVisibility(page == FIRESTORM ? View.GONE : View.VISIBLE);
        ofsDescription.setVisibility(page == FIRESTORM ? View.GONE : View.VISIBLE);
        ofsBadge.setText(strings.tr(ofsReady ? OFS_READY : OPTIONAL));
        ofsBadge.setTextColor(ofsReady ? READY_TINT : MUTED);
        ofsPanel.setBackground(plate(ofsEnabled && ofsReady ? READY_PANEL : PANEL,
                ofsEnabled && ofsReady ? READY_EDGE : LINE, 10));
        ofsToggle.setText(strings.tr(ofsEnabled ? OFS_ENABLED_ON : OFS_ENABLED_OFF));
        ofsToggle.setEnabled(!busy);
        downloadOfs.setVisibility(!downloadingGame && !ofsReady ? View.VISIBLE : View.GONE);
        downloadOfs.setEnabled(!busy);
        ofsToggle.setVisibility(ofsReady || page == SETTINGS ? View.VISIBLE : View.GONE);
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
        gameLanguage.setVisibility(page == RUSSIAN && !hasPack ? View.GONE : View.VISIBLE);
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
        packRemoval.setVisibility(page == SETTINGS && hasPack ? View.VISIBLE : View.GONE);
        packRemoval.setEnabled(!busy);
        updateChip(filesChip, GAME_FILES, baseReady);
        updateChip(packChip, PACK_BADGE, hasPack);
        updateChip(modChip, OFS_TITLE, ofsEnabled && ofsReady);
        updateNavigation();
    }

    private AssetCard asset(LinearLayout parent, String index, String name, String description, Runnable pick) {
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
        TextView heading = text(name, 19, INK, bold);
        heading.setAccessibilityHeading(true);
        title.addView(heading);
        TextView badge = tag("", MUTED);
        title.addView(badge);
        card.addView(header, new LinearLayout.LayoutParams(FULL, WRAP));
        add(card, text(description, 13, MUTED, sans), 6);
        Button action = button("", pick, false);
        add(card, action, 8);
        add(parent, card, 9);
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
        TextView view = text(value, 12, color, mono);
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
        button.setTypeface(primary ? display : bold);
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
