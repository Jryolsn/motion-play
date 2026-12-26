package com.motionplay.phone

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ErrorStateTest {
    @Test
    fun failedBindThenSuccessClearsTheError() {
        val errors = ErrorState()
        errors.camera = "Could not open the camera."
        errors.camera = null
        assertNull(errors.message)
    }

    @Test
    fun cameraErrorSurvivesPoseModelLoading() {
        val errors = ErrorState()
        errors.camera = "Could not open the camera."
        errors.pose = null // onConfigChanged
        assertEquals("Could not open the camera.", errors.message)
    }

    @Test
    fun poseErrorClearsOnNextPose() {
        val errors = ErrorState()
        errors.pose = "Pose detection failed"
        assertEquals("Pose detection failed", errors.message)
        errors.pose = null // onPose
        assertNull(errors.message)
    }

    @Test
    fun cameraErrorShownBeforePoseError() {
        val errors = ErrorState()
        errors.pose = "Pose detection failed"
        errors.camera = "Could not open the camera."
        assertEquals("Could not open the camera.", errors.message)
    }
}
