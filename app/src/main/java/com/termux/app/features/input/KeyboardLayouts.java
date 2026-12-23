package com.termux.app.features.input;

import com.termux.shared.termux.extrakeys.ExtraKeyButton;
import com.termux.shared.termux.extrakeys.ExtraKeysConstants;
import com.termux.shared.termux.settings.properties.TermuxPropertyConstants;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.Iterator;

/**
 * Changes to an extra keys layout, the JSON matrix of rows of keys the keyboard editor works on.
 * Kept independent of UI.
 */
final class KeyboardLayouts {
    private KeyboardLayouts() {}

    /**
     * The app's default two rows with SHIFT next to CTRL and ALT. The rows are seven keys wide like
     * the default ones, so the keys keep their size on phones. PGDN makes room: it is the swipe-up
     * key of PGUP. HOME, END and the arrows keep their places around each other, one column to the
     * right.
     */
    static final String DEFAULT_WITH_SHIFT =
            "[['ESC','/',{key: '-', popup: '|'},{key: 'PGUP', popup: 'PGDN'},'HOME','UP','END'],"
                    + " ['TAB','CTRL','ALT','SHIFT','LEFT','DOWN','RIGHT']]";

    /** Whether {@code matrix} has the keys of the app's default layout, which is used when none is set. */
    static boolean isDefault(JSONArray matrix) throws JSONException {
        return same(matrix, new JSONArray(TermuxPropertyConstants.DEFAULT_IVALUE_EXTRA_KEYS));
    }

    /**
     * Whether a key of {@code matrix} is {@code name}, like "SHIFT", or an alias of it. Keys that
     * only use it in a macro or as their swipe-up key don't count.
     */
    static boolean hasKey(JSONArray matrix, String name) {
        return find(matrix, name) != null;
    }

    /**
     * Add the key {@code name} to {@code matrix} after its ALT key, or else after its CTRL key, or
     * else at the end of its last row.
     *
     * @return The index of the row the key was added to.
     */
    static int addAfterModifiers(JSONArray matrix, String name) throws JSONException {
        int[] position = find(matrix, "ALT");
        if (position == null) position = find(matrix, "CTRL");
        if (position == null) {
            if (matrix.length() == 0 || matrix.optJSONArray(matrix.length() - 1) == null)
                matrix.put(new JSONArray());
            int last = matrix.length() - 1;
            matrix.getJSONArray(last).put(name);
            return last;
        }
        JSONArray row = matrix.getJSONArray(position[0]), changed = new JSONArray();
        for (int k = 0; k < row.length(); k++) {
            changed.put(row.get(k));
            if (k == position[1]) changed.put(name);
        }
        matrix.put(position[0], changed);
        return position[0];
    }

    /** The row and column of the first key {@code name} of {@code matrix}, or null without one. */
    private static int[] find(JSONArray matrix, String name) {
        for (int r = 0; r < matrix.length(); r++) {
            JSONArray row = matrix.optJSONArray(r);
            if (row == null) continue;
            for (int k = 0; k < row.length(); k++) {
                Object key = row.opt(k);
                // An object without "key" is a macro.
                if (key instanceof JSONObject)
                    key = ((JSONObject) key).opt(ExtraKeyButton.KEY_KEY_NAME);
                if (key instanceof String
                        && name.equals(
                                ExtraKeyButton.replaceAlias(
                                        ExtraKeysConstants.CONTROL_CHARS_ALIASES, (String) key)))
                    return new int[] {r, k};
            }
        }
        return null;
    }

    /** Whether two JSON values are the same, whatever the order of the names in their objects. */
    private static boolean same(Object a, Object b) throws JSONException {
        if (a instanceof JSONArray && b instanceof JSONArray) {
            JSONArray x = (JSONArray) a, y = (JSONArray) b;
            if (x.length() != y.length()) return false;
            for (int i = 0; i < x.length(); i++) if (!same(x.get(i), y.get(i))) return false;
            return true;
        }
        if (a instanceof JSONObject && b instanceof JSONObject) {
            JSONObject x = (JSONObject) a, y = (JSONObject) b;
            if (x.length() != y.length()) return false;
            for (Iterator<String> names = x.keys(); names.hasNext(); ) {
                String name = names.next();
                if (!y.has(name) || !same(x.get(name), y.get(name))) return false;
            }
            return true;
        }
        return a.equals(b);
    }
}
