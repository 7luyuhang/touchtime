//
//  SkyGamut.swift
//  App Store product page header
//
//  Keeps the sky's colors within what a display can show, without a jump.
//
//  The app brings a color that sRGB can't show back into range by taking
//  chroma off it 8% at a time (`SkyColorGradient.labToSrgb`). In a sky that's
//  drawn once a minute, how many times that took never shows. In the header,
//  where a sunset goes by in seconds, one time more or one fewer is a jump of
//  the horizon's color from one frame to the next. So the header takes the
//  chroma off first, exactly as much as it takes, and leaves the app none to
//  take.
//

nonisolated enum SkyGamut {
    /// How far past sRGB's range a channel can be and still count as within
    /// it. The app's own allowance, so what's fitted here it leaves alone.
    private static let allowance = 0.0005

    /// `lab`, a color in OKLab, with as much of its chroma as sRGB can show:
    /// all of it, if the color can be shown as it is.
    static func fitted(_ lab: SIMD3<Double>) -> SIMD3<Double> {
        let lightness = min(max(lab.x, 0), 1)
        func color(withChroma share: Double) -> SIMD3<Double> {
            SIMD3(lightness, lab.y * share, lab.z * share)
        }
        guard !isShowable(color(withChroma: 1)) else { return color(withChroma: 1) }

        // The gray of its lightness can be shown, and the color itself can't:
        // the most chroma that can be is somewhere between the two
        var shown = 0.0
        var notShown = 1.0
        for _ in 0..<32 {
            let middle = (shown + notShown) / 2
            if isShowable(color(withChroma: middle)) {
                shown = middle
            } else {
                notShown = middle
            }
        }
        return color(withChroma: shown)
    }

    private static func isShowable(_ lab: SIMD3<Double>) -> Bool {
        let linear = linearSRGB(fromOKLab: lab)
        return linear.min() >= -allowance && linear.max() <= 1 + allowance
    }

    /// Björn Ottosson's OKLab to linear sRGB, as in `SkyColorGradient`.
    private static func linearSRGB(fromOKLab lab: SIMD3<Double>) -> SIMD3<Double> {
        let l = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z
        let m = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z
        let s = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z
        let cubed = SIMD3(l * l * l, m * m * m, s * s * s)
        return SIMD3(
            4.0767416621 * cubed.x - 3.3077115913 * cubed.y + 0.2309699292 * cubed.z,
            -1.2684380046 * cubed.x + 2.6097574011 * cubed.y - 0.3413193965 * cubed.z,
            -0.0041960863 * cubed.x - 0.7034186147 * cubed.y + 1.7076147010 * cubed.z
        )
    }
}
