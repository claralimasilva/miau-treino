package com.clara.miautreino

import android.media.session.PlaybackState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MiauMediaPolicyTest {
    @Test fun playbackRequiresPlayingAndSurvivesOnlyTransientBuffer() {
        assertFalse(MiauMediaPolicy.playing(null, true))
        assertFalse(MiauMediaPolicy.playing(PlaybackState.STATE_BUFFERING, false))
        assertTrue(MiauMediaPolicy.playing(PlaybackState.STATE_PLAYING, false))
        assertTrue(MiauMediaPolicy.playing(PlaybackState.STATE_BUFFERING, true))
        assertFalse(MiauMediaPolicy.playing(PlaybackState.STATE_PAUSED, true))
        assertFalse(MiauMediaPolicy.playing(PlaybackState.STATE_STOPPED, true))
    }

    @Test fun commandsExposeOnlyAdvertisedCapabilities() {
        assertEquals(emptyList<String>(), MiauMediaPolicy.actions(0L))
        assertEquals(listOf("pause"), MiauMediaPolicy.actions(PlaybackState.ACTION_PAUSE))
        assertEquals(listOf("play", "pause", "seek"), MiauMediaPolicy.actions(
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO
        ))
        assertEquals(listOf("previous", "next"), MiauMediaPolicy.actions(
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SKIP_TO_NEXT
        ))
    }
}
