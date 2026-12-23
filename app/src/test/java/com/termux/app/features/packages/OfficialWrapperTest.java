package com.termux.app.features.packages;

import org.junit.Test;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import static org.junit.Assert.assertEquals;

public class OfficialWrapperTest {
    @Test public void rewritesBinaryMetadataAndLinksWithoutChangingDownload() throws Exception {
        assertEquals(0, fixture("wrapper-test.sh", "dpkg"));
    }

    @Test public void officialCommandDisablesRecursiveInstallsAndRestoresState() throws Exception {
        assertEquals(0, fixture("official-command-test.sh", "termux-re-official"));
    }

    @Test public void repositoryPackagesAddAndRemoveTheirSources() throws Exception {
        assertEquals(0, fixture("official-repos-test.sh", "termux-re-official", "dpkg", "../../../../../apt-repo/files"));
    }

    /** Runs a fixture script from the test resources against the assets it tests, given relative to their directory. */
    private static int fixture(String script, String... assets) throws Exception {
        File project = new File(System.getProperty("user.dir"));
        if (!new File(project, "src/main/assets").isDirectory()) project = new File(project, "app");
        List<String> command = new ArrayList<>();
        command.add("bash");
        command.add(new File(project, "src/test/resources/termux-re-compat/" + script).getAbsolutePath());
        for (String asset : assets)
            command.add(new File(project, "src/main/assets/termux-re-compat/" + asset).getCanonicalPath());
        return new ProcessBuilder(command).inheritIO().start().waitFor();
    }
}
