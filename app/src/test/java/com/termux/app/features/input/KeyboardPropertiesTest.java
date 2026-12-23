package com.termux.app.features.input;

import static org.junit.Assert.*;

import com.termux.shared.termux.extrakeys.ExtraKeyButton;
import com.termux.shared.termux.extrakeys.ExtraKeysConstants;
import com.termux.shared.termux.extrakeys.ExtraKeysInfo;
import com.termux.shared.termux.settings.properties.TermuxPropertyConstants;

import org.json.JSONArray;
import org.json.JSONObject;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;

import java.io.StringReader;
import java.util.Properties;

@RunWith(RobolectricTestRunner.class)
public class KeyboardPropertiesTest {
    @Test
    public void savedKeysMacrosPopupsAndSnippetsLoadWithRuntimeParser() throws Exception {
        String json =
                "[[\"ESC\",{\"macro\":\"CTRL c\",\"display\":\"Cancel\",\"popup\":{\"key\":\"hello"
                    + " world\"}},{\"key\":\"echo \\\"hi\\\"\\n"
                    + "\"}]]";
        Properties properties = new Properties();
        properties.load(
                new StringReader(InputFiles.keyboardProperties("# My keyboard\n", json, "all")));
        ExtraKeysInfo info =
                new ExtraKeysInfo(
                        properties.getProperty("extra-keys"),
                        properties.getProperty("extra-keys-style"),
                        ExtraKeysConstants.CONTROL_CHARS_ALIASES);
        assertEquals(3, info.getMatrix()[0].length);
        assertEquals("Cancel", info.getMatrix()[0][1].getDisplay());
        assertEquals("echo \"hi\"\n", info.getMatrix()[0][2].getKey());
    }

    @Test
    public void defaultLayoutOpensWithAllKeysAndSavesUnchanged() throws Exception {
        String original = "# No extra keys set\n";
        // What the editor loads when the file doesn't set extra-keys.
        String[] layout = InputFiles.keyboardLayout(original);
        JSONArray matrix = new JSONArray(layout[0]);
        assertEquals(2, matrix.length());
        // The default has object keys, like {key: '-', popup: '|'}.
        JSONObject minus = matrix.getJSONArray(0).getJSONObject(2);
        assertEquals("-", minus.getString("key"));
        assertEquals("|", minus.getString("popup"));

        Properties properties = new Properties();
        properties.load(
                new StringReader(
                        InputFiles.keyboardProperties(original, matrix.toString(), layout[1])));
        ExtraKeysInfo saved =
                new ExtraKeysInfo(
                        properties.getProperty("extra-keys"),
                        properties.getProperty("extra-keys-style"),
                        ExtraKeysConstants.CONTROL_CHARS_ALIASES);
        ExtraKeysInfo shown =
                new ExtraKeysInfo(
                        TermuxPropertyConstants.DEFAULT_IVALUE_EXTRA_KEYS,
                        TermuxPropertyConstants.DEFAULT_IVALUE_EXTRA_KEYS_STYLE,
                        ExtraKeysConstants.CONTROL_CHARS_ALIASES);
        assertEquals(shown.getMatrix().length, saved.getMatrix().length);
        for (int r = 0; r < shown.getMatrix().length; r++) {
            assertEquals(shown.getMatrix()[r].length, saved.getMatrix()[r].length);
            for (int k = 0; k < shown.getMatrix()[r].length; k++) {
                ExtraKeyButton a = shown.getMatrix()[r][k], b = saved.getMatrix()[r][k];
                assertEquals(a.getKey(), b.getKey());
                assertEquals(a.getDisplay(), b.getDisplay());
                assertEquals(a.getPopup() == null, b.getPopup() == null);
                if (a.getPopup() != null) assertEquals(a.getPopup().getKey(), b.getPopup().getKey());
            }
        }
        assertEquals("|", saved.getMatrix()[0][2].getPopup().getKey());
    }

    private static ExtraKeysInfo parse(String json) throws Exception {
        return new ExtraKeysInfo(
                json,
                TermuxPropertyConstants.DEFAULT_IVALUE_EXTRA_KEYS_STYLE,
                ExtraKeysConstants.CONTROL_CHARS_ALIASES);
    }

    private static String[] keys(ExtraKeyButton[] row) {
        String[] keys = new String[row.length];
        for (int k = 0; k < row.length; k++) keys[k] = row[k].getKey();
        return keys;
    }

    @Test
    public void defaultLayoutHasNoShiftUntilItIsAdded() throws Exception {
        // The layout of a user who never set extra-keys.
        JSONArray matrix = new JSONArray(InputFiles.keyboardLayout("# No extra keys set\n")[0]);
        assertTrue(KeyboardLayouts.isDefault(matrix));
        assertFalse(KeyboardLayouts.hasKey(matrix, "SHIFT"));
        ExtraKeyButton[][] rows = parse(matrix.toString()).getMatrix();
        assertArrayEquals(
                new String[] {"ESC", "/", "-", "HOME", "UP", "END", "PGUP"}, keys(rows[0]));
        assertArrayEquals(
                new String[] {"TAB", "CTRL", "ALT", "LEFT", "DOWN", "RIGHT", "PGDN"},
                keys(rows[1]));
    }

    @Test
    public void defaultLayoutWithShiftKeepsRowWidthsAndAllKeys() throws Exception {
        ExtraKeyButton[][] standard =
                parse(TermuxPropertyConstants.DEFAULT_IVALUE_EXTRA_KEYS).getMatrix();
        ExtraKeyButton[][] rows = parse(KeyboardLayouts.DEFAULT_WITH_SHIFT).getMatrix();
        assertEquals(standard.length, rows.length);
        for (int r = 0; r < rows.length; r++) assertEquals(standard[r].length, rows[r].length);
        assertArrayEquals(
                new String[] {"ESC", "/", "-", "PGUP", "HOME", "UP", "END"}, keys(rows[0]));
        // SHIFT is next to CTRL and ALT, and the arrows are still below HOME, UP and END.
        assertArrayEquals(
                new String[] {"TAB", "CTRL", "ALT", "SHIFT", "LEFT", "DOWN", "RIGHT"},
                keys(rows[1]));

        // Every key and swipe-up key of the default layout can still be reached.
        java.util.Set<String> reachable = new java.util.HashSet<>();
        for (ExtraKeyButton[] row : rows)
            for (ExtraKeyButton key : row) {
                reachable.add(key.getKey());
                if (key.getPopup() != null) reachable.add(key.getPopup().getKey());
            }
        for (ExtraKeyButton[] row : standard)
            for (ExtraKeyButton key : row) {
                assertTrue(key.getKey(), reachable.contains(key.getKey()));
                if (key.getPopup() != null)
                    assertTrue(
                            key.getPopup().getKey(),
                            reachable.contains(key.getPopup().getKey()));
            }
        assertEquals("PGDN", rows[0][3].getPopup().getKey());

        // It opens in the editor as a layout with SHIFT, and is saved like any other layout.
        JSONArray matrix = new JSONArray(KeyboardLayouts.DEFAULT_WITH_SHIFT);
        assertTrue(KeyboardLayouts.hasKey(matrix, "SHIFT"));
        assertFalse(KeyboardLayouts.isDefault(matrix));
        Properties properties = new Properties();
        properties.load(
                new StringReader(
                        InputFiles.keyboardProperties(
                                "bell-character=ignore\n", matrix.toString(), "default")));
        assertEquals("ignore", properties.getProperty("bell-character"));
        ExtraKeyButton[][] saved = parse(properties.getProperty("extra-keys")).getMatrix();
        assertArrayEquals(keys(rows[0]), keys(saved[0]));
        assertArrayEquals(keys(rows[1]), keys(saved[1]));
    }

    @Test
    public void defaultLayoutIsRecognizedHoweverItIsWritten() throws Exception {
        assertTrue(
                KeyboardLayouts.isDefault(
                        new JSONArray(
                                "[[\"ESC\",\"/\",{\"popup\":\"|\",\"key\":\"-\"},\"HOME\",\"UP\",\"END\",\"PGUP\"],"
                                        + "[\"TAB\",\"CTRL\",\"ALT\",\"LEFT\",\"DOWN\",\"RIGHT\",\"PGDN\"]]")));
        // Without the swipe-up key of "-".
        assertFalse(
                KeyboardLayouts.isDefault(
                        new JSONArray(
                                "[['ESC','/','-','HOME','UP','END','PGUP'],"
                                        + "['TAB','CTRL','ALT','LEFT','DOWN','RIGHT','PGDN']]")));
        assertFalse(KeyboardLayouts.isDefault(new JSONArray("[['ESC','TAB']]")));
    }

    @Test
    public void customLayoutGetsShiftAfterAltOrCtrlOrAtTheEnd() throws Exception {
        JSONArray matrix = new JSONArray("[['ESC','UP'],['CTRL',{key: 'ALT', popup: 'F1'},'TAB']]");
        assertEquals(1, KeyboardLayouts.addAfterModifiers(matrix, "SHIFT"));
        ExtraKeyButton[][] rows = parse(matrix.toString()).getMatrix();
        assertArrayEquals(new String[] {"ESC", "UP"}, keys(rows[0]));
        assertArrayEquals(new String[] {"CTRL", "ALT", "SHIFT", "TAB"}, keys(rows[1]));
        assertEquals("F1", rows[1][1].getPopup().getKey());

        // Without ALT it goes after CTRL, also when CTRL is written with its alias.
        matrix = new JSONArray("[['ESC','CONTROL','TAB'],['LEFT','RIGHT']]");
        assertEquals(0, KeyboardLayouts.addAfterModifiers(matrix, "SHIFT"));
        assertArrayEquals(
                new String[] {"ESC", "CTRL", "SHIFT", "TAB"},
                keys(parse(matrix.toString()).getMatrix()[0]));

        // Without both it goes to the end of the last row. A macro that uses ALT is not an ALT key.
        matrix = new JSONArray("[['ESC','TAB'],[{macro: 'ALT x'},'LEFT']]");
        assertEquals(1, KeyboardLayouts.addAfterModifiers(matrix, "SHIFT"));
        rows = parse(matrix.toString()).getMatrix();
        assertEquals(2, rows[0].length);
        assertEquals(3, rows[1].length);
        assertEquals("SHIFT", rows[1][2].getKey());

        matrix = new JSONArray();
        assertEquals(0, KeyboardLayouts.addAfterModifiers(matrix, "SHIFT"));
        assertEquals("[[\"SHIFT\"]]", matrix.toString());
    }

    @Test
    public void shiftKeyIsFoundAsTextObjectOrAlias() throws Exception {
        assertTrue(KeyboardLayouts.hasKey(new JSONArray("[['ESC'],['TAB','SHIFT']]"), "SHIFT"));
        assertTrue(
                KeyboardLayouts.hasKey(
                        new JSONArray("[[{key: 'SHIFT', display: 'Shift'}]]"), "SHIFT"));
        assertTrue(KeyboardLayouts.hasKey(new JSONArray("[['SHFT']]"), "SHIFT"));
        // A macro or a swipe-up key with SHIFT is not a SHIFT key.
        assertFalse(
                KeyboardLayouts.hasKey(
                        new JSONArray("[[{macro: 'SHIFT TAB'},{key: 'TAB', popup: 'SHIFT'}]]"),
                        "SHIFT"));
        assertFalse(KeyboardLayouts.hasKey(new JSONArray("[]"), "SHIFT"));
    }
}
