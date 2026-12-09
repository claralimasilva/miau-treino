package com.clara.miautreino

import java.util.UUID

// DownloadManager does not replace files already present at the destination.
internal fun newUpdateDownloadFilename(): String = "miau-treino-${UUID.randomUUID()}.apk"
