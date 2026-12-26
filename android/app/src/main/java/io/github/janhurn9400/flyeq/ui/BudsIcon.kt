package io.github.janhurn9400.flyeq.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Earbuds
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.janhurn9400.flyeq.AppModel
import io.github.janhurn9400.flyeq.race.CloneModel

/** Icon for a model: headphones for the over-ear "Max" replicas. */
fun budsIcon(model: CloneModel?): ImageVector = if (model?.headphones == true) Icons.Rounded.Headphones else Icons.Rounded.Earbuds

/** Icon for the user's earbuds everywhere in the app; follows the recognised or picked model and the profile shown. */
@Composable
fun budsIcon(model: AppModel): ImageVector {
    val picked by model.cloneModels.collectAsStateWithLifecycle()
    val buds by model.buds.collectAsStateWithLifecycle()
    val profile by model.currentProfileID.collectAsStateWithLifecycle()
    return androidx.compose.runtime.remember(picked, buds.chip, buds.deviceInfo, buds.isReady, profile) {
        if (model.isHeadphones()) Icons.Rounded.Headphones else Icons.Rounded.Earbuds
    }
}
