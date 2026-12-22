# Local patches

This copy of `media_kit_video` 2.0.1 is vendored so playback can:

1. Create the Android output surface at the physical screen size before media opens, then bind `wid`, `android-surface-size`, and `vo=gpu` once. Decode stays at source resolution; the GPU scales onto that screen-sized surface, and mpv keeps the video aspect inside it.
2. Keep `force-window` off and `vid` disabled until that surface is attached, so hardware decode starts on the final surface.
3. Leave the Android surface size unchanged when video parameters arrive. Rotation may resize the surface to the new screen size.
4. Skip the start-of-playback seek in `AndroidVideoController` when the position is still near zero, so the decoder is less likely to restart after the surface is attached.
5. Cap the Windows/desktop output texture to the physical screen after video size is known.
