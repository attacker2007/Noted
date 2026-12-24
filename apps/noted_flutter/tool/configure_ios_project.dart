import 'dart:io';

void main() {
  final appDelegateFile = File('ios/Runner/AppDelegate.swift');
  if (!appDelegateFile.existsSync()) {
    stderr.writeln('ERROR: File not found: ${appDelegateFile.path}');
    exit(1);
  }

  appDelegateFile.writeAsStringSync(_appDelegateSwift);
  stdout.writeln(
    'Configured iOS project: registered noted/pdf_renderer (PDFKit) and '
    'noted/stylus_* (UIKit + UIPencilInteraction + coalesced/predicted touches).',
  );
}

const String _appDelegateSwift = r'''import Flutter
import PDFKit
import UIKit

private final class NotedStylusObservationRecognizer: UIGestureRecognizer {
  var onMoved: ((UITouch, UIEvent?) -> Void)?
  var onEnded: (() -> Void)?
  var onCancelled: (() -> Void)?

  override init(target: Any?, action: Selector?) {
    super.init(target: target, action: action)
    cancelsTouchesInView = false
    delaysTouchesBegan = false
    delaysTouchesEnded = false
    requiresExclusiveTouchType = false
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
    for touch in touches where touch.type == .pencil {
      onMoved?(touch, event)
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
    if touches.contains(where: { $0.type == .pencil }) {
      onEnded?()
    }
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
    if touches.contains(where: { $0.type == .pencil }) {
      onCancelled?()
    }
  }
}

private final class NotedStylusBridge: NSObject,
  FlutterStreamHandler,
  UIGestureRecognizerDelegate {

  private var eventSink: FlutterEventSink?
  private weak var targetView: UIView?
  private var observerRecognizer: NotedStylusObservationRecognizer?
  private var pencilInteraction: AnyObject?
  private var hoverRecognizer: AnyObject?

  func attach(messenger: FlutterBinaryMessenger, view: UIView) {
    targetView = view

    let controlChannel = FlutterMethodChannel(
      name: "noted/stylus_control",
      binaryMessenger: messenger
    )
    controlChannel.setMethodCallHandler { call, result in
      if call.method == "getCapabilities" {
        var squeezeSupported = false
        if #available(iOS 17.5, *) {
          squeezeSupported = true
        }
        let hoverStatus = UIDevice.current.userInterfaceIdiom == .pad
          ? "supported"
          : "unknown"
        result([
          "platformName": "ios-uikit-pencil",
          "stylusDistinction": "supported",
          "pressure": "supported",
          "tilt": "supported",
          "orientation": "supported",
          "hover": hoverStatus,
          "hardwarePalmRejection": "supported",
          "primaryButton": "unsupported",
          "secondaryButton": "unsupported",
          "pencilDoubleTap": "supported",
          "pencilSqueeze": squeezeSupported ? "supported" : "unsupported",
          "predictedPoints": "supported",
          "coalescedPoints": "supported",
          "limitations": [] as [String],
        ])
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let eventChannel = FlutterEventChannel(
      name: "noted/stylus_events",
      binaryMessenger: messenger
    )
    eventChannel.setStreamHandler(self)

    let recognizer = NotedStylusObservationRecognizer(target: nil, action: nil)
    recognizer.delegate = self
    recognizer.onMoved = { [weak self] touch, event in
      self?.handlePencilMoved(touch: touch, event: event)
    }
    recognizer.onEnded = { [weak self] in
      self?.emit(["type": "clearPredicted"])
    }
    recognizer.onCancelled = { [weak self] in
      self?.emit(["type": "palmCancel"])
    }
    view.addGestureRecognizer(recognizer)
    observerRecognizer = recognizer

    if #available(iOS 12.1, *) {
      let interaction = UIPencilInteraction()
      interaction.delegate = self
      view.addInteraction(interaction)
      pencilInteraction = interaction
    }

    if #available(iOS 13.0, *) {
      let hover = UIHoverGestureRecognizer(
        target: self,
        action: #selector(handleHover(_:))
      )
      hover.delegate = self
      hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
      view.addGestureRecognizer(hover)
      hoverRecognizer = hover
    }
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    return true
  }

  private func serializeTouch(_ touch: UITouch, in view: UIView) -> [String: Any] {
    let loc = touch.location(in: view)
    var dict: [String: Any] = [
      "globalX": Double(loc.x),
      "globalY": Double(loc.y),
      "timestampUs": Int64(touch.timestamp * 1_000_000.0),
    ]
    if touch.maximumPossibleForce > 0 {
      dict["pressure"] = Double(min(max(touch.force / touch.maximumPossibleForce, 0.0), 1.0))
    }
    dict["tiltRad"] = Double((.pi / 2.0) - touch.altitudeAngle)
    dict["orientationRad"] = Double(touch.azimuthAngle(in: view))
    return dict
  }

  private func handlePencilMoved(touch: UITouch, event: UIEvent?) {
    guard eventSink != nil, let view = targetView else { return }

    var coalescedPayloads: [[String: Any]] = []
    if let coalesced = event?.coalescedTouches(for: touch), coalesced.count > 1 {
      for t in coalesced.dropLast() {
        coalescedPayloads.append(serializeTouch(t, in: view))
      }
    }

    var predictedPayloads: [[String: Any]] = []
    if let predicted = event?.predictedTouches(for: touch) {
      for t in predicted {
        predictedPayloads.append(serializeTouch(t, in: view))
      }
    }

    let payload: [String: Any] = [
      "type": "coalesced",
      "points": coalescedPayloads,
      "predicted": predictedPayloads,
      "latestTiltRad": Double((.pi / 2.0) - touch.altitudeAngle),
      "latestOrientationRad": Double(touch.azimuthAngle(in: view)),
    ]
    emit(payload)
  }

  @available(iOS 12.1, *)
  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    let ts = Int64(ProcessInfo.processInfo.systemUptime * 1_000_000.0)
    emit([
      "type": "action",
      "button": "doubleTap",
      "timestampUs": ts,
    ])
  }

  @available(iOS 17.5, *)
  func pencilInteraction(
    _ interaction: UIPencilInteraction,
    didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze
  ) {
    guard squeeze.phase == .ended else { return }
    let ts = Int64(ProcessInfo.processInfo.systemUptime * 1_000_000.0)
    emit([
      "type": "action",
      "button": "squeeze",
      "timestampUs": ts,
    ])
  }

  @available(iOS 13.0, *)
  @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
    guard eventSink != nil, let view = targetView else { return }
    let state = recognizer.state
    guard state == .began || state == .changed else { return }
    let loc = recognizer.location(in: view)
    var payload: [String: Any] = [
      "type": "hover",
      "globalX": Double(loc.x),
      "globalY": Double(loc.y),
      "timestampUs": Int64(ProcessInfo.processInfo.systemUptime * 1_000_000.0),
    ]
    if #available(iOS 16.1, *) {
      payload["tiltRad"] = Double((.pi / 2.0) - recognizer.altitudeAngle)
      payload["orientationRad"] = Double(recognizer.azimuthAngle(in: view))
    }
    emit(payload)
  }

  private func emit(_ payload: [String: Any]) {
    if Thread.isMainThread {
      eventSink?(payload)
    } else {
      DispatchQueue.main.async { [weak self] in
        self?.eventSink?(payload)
      }
    }
  }
}

@available(iOS 12.1, *)
extension NotedStylusBridge: UIPencilInteractionDelegate {}

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let pdfQueue = DispatchQueue(label: "io.github.attacker2007.noted.pdf")
  private let stylusBridge = NotedStylusBridge()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      stylusBridge.attach(
        messenger: controller.binaryMessenger,
        view: controller.view
      )

      let channel = FlutterMethodChannel(
        name: "noted/pdf_renderer",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        guard let args = call.arguments as? [String: Any] else {
          result(FlutterError(code: "INVALID_ARGS", message: "Missing arguments", details: nil))
          return
        }

        switch call.method {
        case "inspectPdf":
          guard let typedData = args["pdfBytes"] as? FlutterStandardTypedData else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing pdfBytes", details: nil))
            return
          }
          let pdfData = typedData.data
          self.pdfQueue.async {
            guard let doc = PDFDocument(data: pdfData) else {
              DispatchQueue.main.async {
                result(FlutterError(code: "PDF_INSPECT_ERROR", message: "Could not open PDF", details: nil))
              }
              return
            }
            var boxes: [[String: Double]] = []
            for i in 0..<doc.pageCount {
              let bounds = doc.page(at: i)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 595, height: 842)
              boxes.append([
                "widthPt": Double(bounds.width),
                "heightPt": Double(bounds.height),
              ])
            }
            DispatchQueue.main.async {
              result([
                "pageCount": doc.pageCount,
                "pageBoxes": boxes,
              ])
            }
          }

        case "renderPdfPage":
          guard let typedData = args["pdfBytes"] as? FlutterStandardTypedData else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing pdfBytes", details: nil))
            return
          }
          let pdfData = typedData.data
          let pageIndex = (args["pageIndex"] as? Int) ?? 0
          let requestedScale = (args["scale"] as? Double) ?? 2.0
          let requestedMaxDim = (args["maxDimension"] as? Double) ?? 2048.0
          self.pdfQueue.async {
            guard let doc = PDFDocument(data: pdfData),
                  pageIndex >= 0,
                  pageIndex < doc.pageCount,
                  let page = doc.page(at: pageIndex) else {
              DispatchQueue.main.async {
                result(FlutterError(code: "PDF_RENDER_ERROR", message: "Invalid PDF or page index", details: nil))
              }
              return
            }
            let bounds = page.bounds(for: .mediaBox)
            let maxDim = CGFloat(min(max(requestedMaxDim, 512.0), 4096.0))
            let safeScale = CGFloat(min(max(requestedScale, 0.5), 4.0))
            let fitCap = maxDim / max(bounds.width, bounds.height, 1.0)
            let scale = max(min(safeScale, fitCap), 0.25)
            let size = CGSize(
              width: max(1.0, (bounds.width * scale).rounded()),
              height: max(1.0, (bounds.height * scale).rounded())
            )
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let image = renderer.image { ctx in
              UIColor.white.setFill()
              ctx.fill(CGRect(origin: .zero, size: size))
              ctx.cgContext.translateBy(x: 0, y: size.height)
              ctx.cgContext.scaleBy(x: scale, y: -scale)
              page.draw(with: .mediaBox, to: ctx.cgContext)
            }
            let png = image.pngData()
            DispatchQueue.main.async {
              if let png = png {
                result(FlutterStandardTypedData(bytes: png))
              } else {
                result(FlutterError(code: "PDF_RENDER_ERROR", message: "PNG encoding failed", details: nil))
              }
            }
          }

        case "exportAnnotatedPdf":
          guard let rawPages = args["pages"] as? [[String: Any]],
                !rawPages.isEmpty else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing pages", details: nil))
            return
          }
          let rawAssets = (args["assets"] as? [String: [String: Any]]) ?? [:]
          self.pdfQueue.async {
            var pdfDocs: [String: PDFDocument] = [:]
            var imagesByAsset: [String: UIImage] = [:]
            for (assetId, meta) in rawAssets {
              guard let typed = meta["bytes"] as? FlutterStandardTypedData else { continue }
              let mime = (meta["mimeType"] as? String) ?? ""
              if mime == "application/pdf", let doc = PDFDocument(data: typed.data) {
                pdfDocs[assetId] = doc
              } else if let img = UIImage(data: typed.data) {
                imagesByAsset[assetId] = img
              }
            }

            let first = rawPages[0]
            let firstBounds = CGRect(
              x: 0,
              y: 0,
              width: max(1.0, CGFloat((first["widthPt"] as? Double) ?? 595.0)),
              height: max(1.0, CGFloat((first["heightPt"] as? Double) ?? 842.0))
            )
            let pdfRenderer = UIGraphicsPDFRenderer(bounds: firstBounds)
            let outData = pdfRenderer.pdfData { rendererCtx in
              for pageDict in rawPages {
                let pageW = max(1.0, CGFloat((pageDict["widthPt"] as? Double) ?? 595.0))
                let pageH = max(1.0, CGFloat((pageDict["heightPt"] as? Double) ?? 842.0))
                let originX = CGFloat((pageDict["originXPt"] as? Double) ?? 0.0)
                let originY = CGFloat((pageDict["originYPt"] as? Double) ?? 0.0)
                let pageBounds = CGRect(x: 0, y: 0, width: pageW, height: pageH)
                rendererCtx.beginPage(withBounds: pageBounds, pageInfo: [:])
                let cgCtx = rendererCtx.cgContext

                UIColor.white.setFill()
                cgCtx.fill(pageBounds)

                if let assetId = pageDict["assetId"] as? String {
                  if let doc = pdfDocs[assetId] {
                    let assetPageIdx = (pageDict["assetPageIndex"] as? Int) ?? 0
                    if assetPageIdx >= 0,
                       assetPageIdx < doc.pageCount,
                       let pdfPage = doc.page(at: assetPageIdx) {
                      let mediaBox = pdfPage.bounds(for: .mediaBox)
                      let sx = pageW / max(mediaBox.width, 1.0)
                      let sy = pageH / max(mediaBox.height, 1.0)
                      cgCtx.saveGState()
                      cgCtx.translateBy(x: 0, y: pageH)
                      cgCtx.scaleBy(x: sx, y: -sy)
                      cgCtx.translateBy(x: -mediaBox.origin.x, y: -mediaBox.origin.y)
                      pdfPage.draw(with: .mediaBox, to: cgCtx)
                      cgCtx.restoreGState()
                    }
                  } else if let img = imagesByAsset[assetId] {
                    img.draw(in: pageBounds)
                  }
                }

                let strokes = (pageDict["strokes"] as? [[String: Any]]) ?? []
                let drawStroke: ([String: Any]) -> Void = { stroke in
                  guard let pts = stroke["points"] as? [[String: Any]],
                        !pts.isEmpty else { return }
                  let kind = (stroke["kind"] as? String) ?? "pen"
                  let argb = (stroke["colorArgb"] as? NSNumber)?.int64Value ?? 0xFF1F2937
                  let r = CGFloat((argb >> 16) & 0xFF) / 255.0
                  let g = CGFloat((argb >> 8) & 0xFF) / 255.0
                  let b = CGFloat(argb & 0xFF) / 255.0
                  let opacity = CGFloat(min(max((stroke["opacity"] as? Double) ?? 1.0, 0.0), 1.0))
                  let baseWidth = CGFloat((stroke["baseWidthPt"] as? Double) ?? 2.0)
                  let hasRealPressure = (stroke["hasRealPressure"] as? Bool) ?? false

                  cgCtx.saveGState()
                  cgCtx.setLineCap(.round)
                  cgCtx.setLineJoin(.round)
                  cgCtx.setStrokeColor(red: r, green: g, blue: b, alpha: opacity)
                  cgCtx.setFillColor(red: r, green: g, blue: b, alpha: opacity)

                  let widthFor: (Double?) -> CGFloat = { pressure in
                    if kind == "highlighter" || pressure == nil {
                      return baseWidth
                    }
                    let clamped = min(max(pressure!, 0.0), 1.0)
                    return baseWidth * CGFloat(0.45 + 0.95 * clamped)
                  }

                  if pts.count == 1 {
                    let x = CGFloat((pts[0]["x"] as? Double) ?? 0.0) - originX
                    let y = CGFloat((pts[0]["y"] as? Double) ?? 0.0) - originY
                    let w = widthFor(hasRealPressure ? (pts[0]["pressure"] as? Double) : nil)
                    cgCtx.fillEllipse(in: CGRect(x: x - w / 2.0, y: y - w / 2.0, width: w, height: w))
                    cgCtx.restoreGState()
                    return
                  }

                  if kind == "pen" && hasRealPressure {
                    for i in 0..<(pts.count - 1) {
                      let ax = CGFloat((pts[i]["x"] as? Double) ?? 0.0) - originX
                      let ay = CGFloat((pts[i]["y"] as? Double) ?? 0.0) - originY
                      let bx = CGFloat((pts[i + 1]["x"] as? Double) ?? 0.0) - originX
                      let by = CGFloat((pts[i + 1]["y"] as? Double) ?? 0.0) - originY
                      let pa = pts[i]["pressure"] as? Double
                      let pb = pts[i + 1]["pressure"] as? Double
                      let avgP: Double?
                      if let pa = pa, let pb = pb {
                        avgP = (pa + pb) / 2.0
                      } else {
                        avgP = pa ?? pb
                      }
                      cgCtx.setLineWidth(widthFor(avgP))
                      cgCtx.beginPath()
                      cgCtx.move(to: CGPoint(x: ax, y: ay))
                      cgCtx.addLine(to: CGPoint(x: bx, y: by))
                      cgCtx.strokePath()
                    }
                  } else {
                    cgCtx.setLineWidth(baseWidth)
                    cgCtx.beginPath()
                    let x0 = CGFloat((pts[0]["x"] as? Double) ?? 0.0) - originX
                    let y0 = CGFloat((pts[0]["y"] as? Double) ?? 0.0) - originY
                    cgCtx.move(to: CGPoint(x: x0, y: y0))
                    for i in 1..<pts.count {
                      let xi = CGFloat((pts[i]["x"] as? Double) ?? 0.0) - originX
                      let yi = CGFloat((pts[i]["y"] as? Double) ?? 0.0) - originY
                      cgCtx.addLine(to: CGPoint(x: xi, y: yi))
                    }
                    cgCtx.strokePath()
                  }
                  cgCtx.restoreGState()
                }

                for s in strokes where ((s["kind"] as? String) ?? "pen") == "highlighter" {
                  drawStroke(s)
                }
                for s in strokes where ((s["kind"] as? String) ?? "pen") == "pen" {
                  drawStroke(s)
                }
              }
            }
            DispatchQueue.main.async {
              result(FlutterStandardTypedData(bytes: outData))
            }
          }

        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
''';
