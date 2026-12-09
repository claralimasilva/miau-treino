package com.clara.miautreino

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class UpdateDownloadFilenameTest {
    @get:Rule
    val downloads = TemporaryFolder()

    @Test
    fun newDownloadDoesNotReuseAnExistingApkDestination() {
        downloads.newFile("miau-treino.apk")
        downloads.newFile(newUpdateDownloadFilename())

        val nextName = newUpdateDownloadFilename()

        assertTrue(nextName.matches(Regex("miau-treino-[a-f0-9-]{36}\\.apk")))
        assertFalse(File(downloads.root, nextName).exists())
    }
}
