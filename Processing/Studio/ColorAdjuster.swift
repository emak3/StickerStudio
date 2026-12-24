import CoreImage
import CoreImage.CIFilterBuiltins
import os

/// 画像調整とフィルター。
enum ColorAdjuster {
    static func apply(_ adjustments: AdjustmentSettings, _ filter: FilterSettings, to raster: Raster, shortSide: Double, bleed: Int = 0) throws -> Raster {
        guard !adjustments.isIdentity || (filter.kind != .none && filter.intensity > 0) else { return raster }
        // 枠の外まで描いてあっても、模様や周辺の暗さの位置は、枠に合わせる。
        let input = CIImage(cgImage: try raster.cgImage()).transformed(by: .init(translationX: -Double(bleed), y: -Double(bleed)))
        let core = input.extent.insetBy(dx: Double(bleed), dy: Double(bleed))
        var image = input
        if adjustments.noiseReduction > 0 {
            image = image.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": adjustments.noiseReduction * 0.06, kCIInputSharpnessKey: 0.3]).keepingShape(of: input)
        }
        image = adjust(image, adjustments)
        if filter.kind != .none, filter.intensity > 0 {
            let mix = CIFilter.dissolveTransition()
            mix.inputImage = image
            mix.targetImage = filtered(image, filter, shortSide: shortSide, core: core).cropped(to: input.extent)
            mix.time = Float(min(1, filter.intensity))
            image = mix.outputImage ?? image
        }
        if adjustments.clarity != 0 { image = clarity(image, adjustments.clarity, shortSide: shortSide) }
        if adjustments.sharpness > 0 {
            image = image.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: adjustments.sharpness * 2])
        }
        if adjustments.vignette != 0 { image = vignette(image, adjustments.vignette, in: core).keepingShape(of: image) }
        if adjustments.grain > 0 { image = grain(image, adjustments.grain, in: input.extent) }
        if adjustments.blur > 0 { image = image.applyingGaussianBlur(sigma: adjustments.blur * shortSide * 0.05) }
        guard let result = StickerRenderer.colorContext.createCGImage(image, from: input.extent, format: .RGBA8, colorSpace: Raster.colorSpace)
        else { throw ImageError.encodingFailed }
        return try Raster(result, width: raster.width, height: raster.height)
    }

    private static func adjust(_ input: CIImage, _ value: AdjustmentSettings) -> CIImage {
        var image = input
        if value.exposure != 0 { image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: value.exposure * 2]) }
        if value.temperature != 0 || value.tint != 0 {
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6_500 + value.temperature * 3_000, y: value.tint * 100),
                "inputTargetNeutral": CIVector(x: 6_500, y: 0),
            ])
        }
        if value.brightness != 0 || value.contrast != 0 || value.saturation != 0 {
            image = controls(image, brightness: value.brightness * 0.4, contrast: 1 + value.contrast * 0.6, saturation: 1 + value.saturation)
        }
        return value.needsLookup ? lookup(image, value.lookup) : image
    }

    // MARK: 色の表

    private static let cubes = OSAllocatedUnfairLock<[(AdjustmentSettings, Data)]>(initialState: [])

    private static func lookup(_ image: CIImage, _ settings: AdjustmentSettings) -> CIImage {
        let side = 40
        let data = cubes.withLock { $0.first { $0.0 == settings }?.1 } ?? {
            let data = ColorScience.cube(settings, side: side)
            cubes.withLock { $0 = Array(($0 + [(settings, data)]).suffix(12)) }
            return data
        }()
        return image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": side, "inputCubeData": data, "inputColorSpace": Raster.colorSpace])
    }

    // MARK: 周りの画素も使う効果

    private static func clarity(_ image: CIImage, _ amount: Double, shortSide: Double) -> CIImage {
        // 広い範囲との差だけを強めて、細かいノイズは目立たせない。
        image.applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: shortSide * 0.03, kCIInputIntensityKey: amount * 0.7]).keepingShape(of: image)
    }

    private static func vignette(_ image: CIImage, _ amount: Double, in extent: CGRect) -> CIImage {
        let filter = CIFilter.radialGradient()
        filter.center = CGPoint(x: extent.midX, y: extent.midY)
        filter.radius0 = Float(extent.width * 0.25)
        filter.radius1 = Float(hypot(extent.width, extent.height) * 0.55)
        filter.color0 = .clear
        filter.color1 = CIColor(red: amount > 0 ? 0 : 1, green: amount > 0 ? 0 : 1, blue: amount > 0 ? 0 : 1, alpha: abs(amount) * 0.85)
        return (filter.outputImage ?? image).cropped(to: image.extent).composited(over: image)
    }

    private static func grain(_ image: CIImage, _ amount: Double, in extent: CGRect) -> CIImage {
        guard let noise = CIFilter.randomGenerator().outputImage else { return image }
        let gray = noise.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)]).cropped(to: extent)
        let blended = gray.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: image])
        let mix = CIFilter.dissolveTransition()
        mix.inputImage = image
        mix.targetImage = blended.keepingShape(of: image)
        mix.time = Float(amount * 0.6)
        return mix.outputImage ?? image
    }

    private static func filtered(_ image: CIImage, _ filter: FilterSettings, shortSide: Double, core: CGRect) -> CIImage {
        switch filter.kind {
        case .none: return image
        case .mono: return image.applyingFilter("CIPhotoEffectMono")
        case .sepia: return image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 1])
        case .vivid: return controls(image.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.8]), brightness: 0, contrast: 1.08, saturation: 1.3)
        case .soft: return controls(image, brightness: 0.06, contrast: 0.85, saturation: 0.85)
        case .highContrast: return controls(image, brightness: 0, contrast: 1.5, saturation: 1.05)
        case .custom: return image.applyingFilter("CIColorMonochrome", parameters: [
            kCIInputColorKey: CIColor(cgColor: filter.customColor.cgColor), kCIInputIntensityKey: 1])
        case .cinematic:
            var look = AdjustmentSettings()
            look.balance = ColorBalance(shadows: .init(red: -0.35, green: 0.02, blue: 0.35), midtones: .init(red: 0.1, green: 0, blue: -0.05), highlights: .init(red: 0.3, green: 0.08, blue: -0.35))
            look.curves.master = [CGPoint(x: 0, y: 0.02), CGPoint(x: 0.25, y: 0.19), CGPoint(x: 0.75, y: 0.8), CGPoint(x: 1, y: 0.98)]
            return lookup(image, look)
        case .vintage:
            var look = AdjustmentSettings()
            look.curves.master = [CGPoint(x: 0, y: 0.1), CGPoint(x: 0.5, y: 0.52), CGPoint(x: 1, y: 0.92)]
            look.curves.blue = [CGPoint(x: 0, y: 0.12), CGPoint(x: 1, y: 0.82)]
            look.vibrance = -0.3
            return grain(vignette(lookup(image, look), 0.35, in: core).keepingShape(of: image), 0.35, in: image.extent)
        case .neon:
            // 輪郭の色を光らせ、暗くした元の絵に重ねる。
            let edges = controls(image.applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 6]), brightness: 0, contrast: 1.1, saturation: 2)
            let glow = edges.applyingGaussianBlur(sigma: shortSide * 0.008).applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: edges])
            let dark = controls(image, brightness: -0.12, contrast: 0.7, saturation: 1.2)
            return glow.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: dark]).keepingShape(of: image)
        case .glow: return image.applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: shortSide * 0.03, kCIInputIntensityKey: 0.9])
        case .blur: return image.applyingGaussianBlur(sigma: shortSide * 0.025)
        case .pixelate: return image.applyingFilter("CIPixellate", parameters: [
            kCIInputCenterKey: CIVector(x: 0, y: 0), kCIInputScaleKey: max(2, (shortSide / 40).rounded())])
        case .pastel:
            var look = AdjustmentSettings()
            look.curves.master = [CGPoint(x: 0, y: 0.3), CGPoint(x: 0.5, y: 0.72), CGPoint(x: 1, y: 1)]
            return lookup(image, look)
        case .comic: return controls(image, brightness: 0.12, contrast: 0.95, saturation: 0.9).applyingFilter("CIComicEffect").keepingShape(of: image)
        case .manga: return image.applyingFilter("CIDotScreen", parameters: [
            kCIInputCenterKey: CIVector(x: core.midX, y: core.midY), kCIInputAngleKey: 0.6, kCIInputWidthKey: max(3, shortSide / 75), kCIInputSharpnessKey: 0.8]).keepingShape(of: image)
        case .sketch:
            let lines = image.applyingFilter("CILineOverlay", parameters: ["inputNRNoiseLevel": 0.07, "inputNRSharpness": 0.7, "inputEdgeIntensity": 1, "inputThreshold": 0.1, "inputContrast": 50])
            return lines.composited(over: CIImage(color: .white).cropped(to: image.extent)).keepingShape(of: image)
        case .poster: return controls(image, brightness: 0, contrast: 1.15, saturation: 1.4).applyingFilter("CIColorPosterize", parameters: ["inputLevels": 5]).keepingShape(of: image)
        case .stipple: return image.applyingFilter("CIPointillize", parameters: [kCIInputRadiusKey: max(2, shortSide / 90), kCIInputCenterKey: CIVector(x: 0, y: 0)]).keepingShape(of: image)
        case .crystal: return image.applyingFilter("CICrystallize", parameters: [kCIInputRadiusKey: max(3, shortSide / 36), kCIInputCenterKey: CIVector(x: 0, y: 0)]).keepingShape(of: image)
        case .duotone: return toned(image, dark: RGBAColor(red: 0.13, green: 0.1, blue: 0.62), light: RGBAColor(red: 1, green: 0.62, blue: 0.72))
        case .sunset: return toned(image, dark: RGBAColor(red: 0.27, green: 0.04, blue: 0.35), light: RGBAColor(red: 1, green: 0.78, blue: 0.35))
        case .aurora:
            let colors: [(Double, CIColor)] = [(0, CIColor(red: 1, green: 0.25, blue: 0.5)), (0.5, CIColor(red: 1, green: 0.85, blue: 0.2)), (1, CIColor(red: 0.15, green: 0.6, blue: 1))]
            func ramp(_ a: (Double, CIColor), _ b: (Double, CIColor)) -> CIImage {
                let filter = CIFilter.linearGradient(), extent = core
                (filter.point0, filter.point1) = (CGPoint(x: extent.minX + extent.width * a.0, y: extent.minY), CGPoint(x: extent.minX + extent.width * b.0, y: extent.minY))
                (filter.color0, filter.color1) = (a.1, b.1)
                return filter.outputImage ?? CIImage.empty()
            }
            let half = CGRect(x: image.extent.minX, y: image.extent.minY, width: core.midX - image.extent.minX, height: image.extent.height)
            let rainbow = ramp(colors[0], colors[1]).cropped(to: half).composited(over: ramp(colors[1], colors[2]).cropped(to: image.extent))
            return rainbow.applyingFilter("CIOverlayBlendMode", parameters: [kCIInputBackgroundImageKey: controls(image, brightness: 0.14, contrast: 0.9, saturation: 0.3)]).keepingShape(of: image)
        case .misprint: return misprinted(image, by: max(2, shortSide * 0.018)).keepingShape(of: image)
        case .glitch:
            // 決まった高さの帯だけを、左右にずらす。
            let base = misprinted(image, by: max(1, shortSide * 0.01)), extent = core
            let bands: [(Double, Double, Double)] = [(0.12, 0.05, 0.06), (0.3, 0.03, -0.09), (0.42, 0.08, 0.04), (0.61, 0.04, -0.06), (0.74, 0.07, 0.08), (0.9, 0.03, -0.05)]
            return bands.reduce(base) { result, band in
                let strip = CGRect(x: extent.minX - extent.width, y: extent.minY + extent.height * band.0, width: extent.width * 3, height: extent.height * band.1)
                return base.cropped(to: strip).transformed(by: .init(translationX: (extent.width * band.2).rounded(), y: 0)).composited(over: result)
            }.keepingShape(of: image)
        case .scanlines:
            let glow = image.applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: shortSide * 0.015, kCIInputIntensityKey: 0.6])
            return stripes(CIColor(red: 0, green: 0.02, blue: 0.08, alpha: 0.45), width: shortSide / 110, in: image.extent).composited(over: misprinted(glow, by: max(1, shortSide * 0.005))).keepingShape(of: image)
        case .thermal: return image.applyingFilter("CIThermal").keepingShape(of: image)
        case .xray: return image.applyingFilter("CIXRay").keepingShape(of: image)
        case .negative: return image.applyingFilter("CIColorInvert").keepingShape(of: image)
        case .halftone: return image.applyingFilter("CICMYKHalftone", parameters: [
            kCIInputCenterKey: CIVector(x: core.midX, y: core.midY), kCIInputWidthKey: max(3, shortSide / 70), kCIInputSharpnessKey: 0.7]).keepingShape(of: image)
        }
    }

    /// 明るさを、暗い色から明るい色への段階に置き換える。
    private static func toned(_ image: CIImage, dark: RGBAColor, light: RGBAColor) -> CIImage {
        var look = AdjustmentSettings()
        look.gradientMap = GradientMap(isEnabled: true, dark: dark, light: light)
        return lookup(image, look)
    }

    /// 赤と青の版を、左右にずらして重ねる。
    private static func misprinted(_ image: CIImage, by distance: Double) -> CIImage {
        func plate(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ x: Double) -> CIImage {
            image.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)])
                .transformed(by: .init(translationX: x.rounded(), y: 0))
        }
        return plate(1, 0, 0, -distance).applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: plate(0, 1, 0, 0)])
            .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: plate(0, 0, 1, distance)])
    }

    private static func stripes(_ color: CIColor, width: Double, in extent: CGRect) -> CIImage {
        let filter = CIFilter.stripesGenerator()
        (filter.color0, filter.color1, filter.width, filter.sharpness) = (color, .clear, Float(max(1, width)), 1)
        return (filter.outputImage ?? CIImage.empty()).transformed(by: .init(rotationAngle: .pi / 2)).cropped(to: extent)
    }

    private static func controls(_ image: CIImage, brightness: Double, contrast: Double, saturation: Double) -> CIImage {
        image.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: brightness, kCIInputContrastKey: contrast, kCIInputSaturationKey: saturation])
    }
}

extension CIImage {
    /// 色だけを自分のものにし、透明度は `original` のまま変えない。
    fileprivate func keepingShape(of original: CIImage) -> CIImage {
        applyingFilter("CISourceAtopCompositing", parameters: [kCIInputBackgroundImageKey: original]).cropped(to: original.extent)
    }
}
