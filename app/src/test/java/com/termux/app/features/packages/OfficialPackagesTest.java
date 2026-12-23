package com.termux.app.features.packages;

import org.junit.Test;
import org.junit.Rule;
import org.junit.rules.TemporaryFolder;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.SequenceInputStream;
import static org.junit.Assert.*;

public class OfficialPackagesTest {
    @Rule public TemporaryFolder temporary = new TemporaryFolder();

    @Test public void partialInstallNeverReportsEnabled() throws Exception {
        File prefix = temporary.newFolder();
        String[] required = {"etc/apt/sources.list.d/termux-re-official.list",
            "etc/apt/apt.conf.d/90termux-re-compat", "etc/apt/preferences.d/termux-re-official",
            "share/keyrings/termux-re-official.gpg"};
        assertFalse(OfficialPackages.enabled(prefix));
        for (int i = 0; i < required.length; i++) {
            File file = new File(prefix, required[i]);
            file.getParentFile().mkdirs();
            assertTrue(file.createNewFile());
            assertEquals(i == required.length - 1, OfficialPackages.enabled(prefix));
        }
        for (String path : required) {
            File file = new File(prefix, path);
            assertTrue(file.delete());
            assertFalse(OfficialPackages.enabled(prefix));
            assertTrue(file.createNewFile());
        }
    }

    @Test public void assetVersionFollowsContent() throws Exception {
        File assets = assetDirectory();
        String version = OfficialPackages.version(name -> new FileInputStream(new File(assets, name)));
        assertEquals(64, version.length());
        assertEquals(version, OfficialPackages.version(name -> new FileInputStream(new File(assets, name))));
        // One changed byte in any asset is a new version.
        String changed = OfficialPackages.version(name -> name.equals("dpkg")
            ? new SequenceInputStream(new FileInputStream(new File(assets, name)), new ByteArrayInputStream(new byte[]{'\n'}))
            : new FileInputStream(new File(assets, name)));
        assertNotEquals(version, changed);
    }

    @Test public void missingAndEarlierStagingsAreRefreshed() throws Exception {
        File directory = new File(temporary.getRoot(), "libexec/termux-re-compat");
        // Never staged, like after a new installation.
        assertTrue(OfficialPackages.isStale(directory, "new"));
        assertTrue(directory.mkdirs());
        // Staged by a version that did not record its assets.
        assertTrue(OfficialPackages.isStale(directory, "new"));
        OfficialPackages.writeVersion(directory, "old");
        assertEquals("old", OfficialPackages.readVersion(directory));
        assertTrue(OfficialPackages.isStale(directory, "new"));
        OfficialPackages.writeVersion(directory, "new");
        assertFalse(OfficialPackages.isStale(directory, "new"));
        assertFalse(new File(directory, OfficialPackages.VERSION_FILE + ".tmp").exists());
    }

    @Test public void sourcesWrittenByTheCommandAreManaged() {
        for (String name : new String[]{"termux-re-official.list", "termux-re-x11.list", "termux-re-tur.list"})
            assertTrue(name, OfficialPackages.isManagedSource(name));
        // A source of the user, even for the same repository.
        for (String name : new String[]{"sources.list", "x11.list", "tur.list", "termux-re-mine.list"})
            assertFalse(name, OfficialPackages.isManagedSource(name));
    }

    private static File assetDirectory() {
        File project = new File(System.getProperty("user.dir"));
        if (!new File(project, "src/main/assets").isDirectory()) project = new File(project, "app");
        return new File(project, "src/main/assets/termux-re-compat");
    }
}
