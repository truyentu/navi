package vn.navi.features.location

import android.content.Context

object FlavorLocationSourceFactory {
    fun create(context: Context): DualStreamLocationSource = AndroidGpsLocationSource(context)
}
