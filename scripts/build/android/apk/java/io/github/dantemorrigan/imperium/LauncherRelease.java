package io.github.dantemorrigan.imperium;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

// Portable release ordering, independent of Android and GitHub response order.
final class LauncherRelease implements Comparable<LauncherRelease> {
    private static final Pattern TAG = Pattern.compile("^v?(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})(?:-([A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)*))?$");
    private final int[] core;
    private final String[] pre;
    private LauncherRelease(int[] core, String[] pre) { this.core = core; this.pre = pre; }

    static LauncherRelease parse(String tag) {
        if (tag == null || tag.length() > 80) return null;
        Matcher m = TAG.matcher(tag);
        if (!m.matches()) return null;
        String suffix = m.group(4);
        String[] parts = suffix == null ? null : suffix.split("\\.");
        if (parts != null) {
            for (String part : parts)
                if (numeric(part) && part.length() > 1 && part.charAt(0) == '0') return null;
        }
        return new LauncherRelease(new int[] {Integer.parseInt(m.group(1)), Integer.parseInt(m.group(2)),
                Integer.parseInt(m.group(3))}, parts);
    }

    boolean prerelease() { return pre != null; }

    private static boolean numeric(String word) {
        for (int i = 0; i < word.length(); ++i)
            if (word.charAt(i) < '0' || word.charAt(i) > '9') return false;
        return true;
    }

    @Override public int compareTo(LauncherRelease other) {
        for (int i = 0; i < core.length; ++i) {
            int diff = Integer.compare(core[i], other.core[i]);
            if (diff != 0) return diff;
        }
        if (pre == null || other.pre == null)
            return Boolean.compare(pre == null, other.pre == null);
        for (int i = 0; i < Math.min(pre.length, other.pre.length); ++i) {
            boolean a = numeric(pre[i]), b = numeric(other.pre[i]);
            int diff;
            if (a && b) {
                diff = Integer.compare(pre[i].length(), other.pre[i].length());
                if (diff == 0) diff = pre[i].compareTo(other.pre[i]);
            } else if (a != b) diff = a ? -1 : 1;
            else diff = pre[i].compareTo(other.pre[i]);
            if (diff != 0) return diff;
        }
        return Integer.compare(pre.length, other.pre.length);
    }
}
