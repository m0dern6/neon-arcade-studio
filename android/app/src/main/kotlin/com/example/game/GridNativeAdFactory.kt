package com.neon.arcade.studio

import android.content.Context
import android.view.LayoutInflater
import android.view.View
import android.widget.ImageView
import android.widget.TextView
import com.google.android.gms.ads.nativead.MediaView
import com.google.android.gms.ads.nativead.NativeAd
import com.google.android.gms.ads.nativead.NativeAdView
import io.flutter.plugins.googlemobileads.NativeAdFactory

class GridNativeAdFactory(private val context: Context) : NativeAdFactory {

    override fun createNativeAd(
        nativeAd: NativeAd,
        customOptions: Map<String, Any>?
    ): NativeAdView {
        val adView = LayoutInflater.from(context)
            .inflate(R.layout.native_grid_ad_card, null) as NativeAdView

        val iconView = adView.findViewById<ImageView>(R.id.ad_app_icon)
        val mediaView = adView.findViewById<MediaView>(R.id.ad_media)
        val headlineView = adView.findViewById<TextView>(R.id.ad_headline)
        val bodyView = adView.findViewById<TextView>(R.id.ad_body)
        val ctaView = adView.findViewById<TextView>(R.id.ad_call_to_action)

        val mediaContent = nativeAd.mediaContent
        if (mediaContent != null) {
            mediaView.mediaContent = mediaContent
            mediaView.visibility = View.VISIBLE
            adView.mediaView = mediaView
        } else {
            mediaView.visibility = View.GONE
        }

        val icon = nativeAd.icon
        if (icon != null) {
            iconView.setImageDrawable(icon.drawable)
            iconView.visibility = View.VISIBLE
            adView.iconView = iconView
        } else {
            iconView.visibility = View.GONE
        }

        headlineView.text = nativeAd.headline ?: ""
        adView.headlineView = headlineView

        val body = nativeAd.body
        if (!body.isNullOrBlank()) {
            bodyView.text = body
            bodyView.visibility = View.VISIBLE
            adView.bodyView = bodyView
        } else {
            bodyView.visibility = View.GONE
        }

        val cta = nativeAd.callToAction
        if (!cta.isNullOrBlank()) {
            ctaView.text = cta
            ctaView.visibility = View.VISIBLE
            adView.callToActionView = ctaView
        } else {
            ctaView.visibility = View.GONE
        }

        adView.setNativeAd(nativeAd)
        return adView
    }
}
