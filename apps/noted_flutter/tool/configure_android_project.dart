import 'dart:io';

const String _applicationId = 'io.github.attacker2007.noted';
const String _appLabel = 'Noted';

const String _keystoreImports = '''
import java.io.FileInputStream
import java.util.Properties

''';

const String _keystoreLoaderBlock = '''
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {''';

const String _signingConfigsBlock = '''
    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {''';

const String _releaseSigningAssignment = '''
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }''';

void main(List<String> args) {
  final requireReleaseSigning = args.contains('--require-release-signing');

  final keyPropsFile = File('android/key.properties');
  final keystoreFile = File('android/app/upload-keystore.jks');
  if (requireReleaseSigning) {
    if (!keyPropsFile.existsSync()) {
      stderr.writeln(
        'ERROR: Missing required signing file: ${keyPropsFile.path}',
      );
      exit(1);
    }
    if (!keystoreFile.existsSync()) {
      stderr.writeln(
        'ERROR: Missing required keystore file: ${keystoreFile.path}',
      );
      exit(1);
    }
  }

  final gradleFile = File('android/app/build.gradle.kts');
  if (!gradleFile.existsSync()) {
    stderr.writeln('ERROR: File not found: ${gradleFile.path}');
    exit(1);
  }
  final manifestFile = File('android/app/src/main/AndroidManifest.xml');
  if (!manifestFile.existsSync()) {
    stderr.writeln('ERROR: File not found: ${manifestFile.path}');
    exit(1);
  }

  var gradle = gradleFile.readAsStringSync();

  final appIdPattern = RegExp(r'applicationId\s*=\s*"[^"]*"');
  if (!appIdPattern.hasMatch(gradle)) {
    stderr.writeln('ERROR: Could not find applicationId in ${gradleFile.path}');
    exit(1);
  }
  gradle = gradle.replaceFirst(
    appIdPattern,
    'applicationId = "$_applicationId"',
  );

  if (!gradle.contains('import java.util.Properties')) {
    gradle = '$_keystoreImports$gradle';
  }

  if (!gradle.contains('val keystorePropertiesFile =')) {
    final androidBlockPattern = RegExp(r'^android\s*\{', multiLine: true);
    if (!androidBlockPattern.hasMatch(gradle)) {
      stderr.writeln(
        'ERROR: Could not find android { block in ${gradleFile.path}',
      );
      exit(1);
    }
    gradle = gradle.replaceFirst(androidBlockPattern, _keystoreLoaderBlock);
  }

  if (!gradle.contains('signingConfigs {')) {
    final buildTypesPattern = RegExp(r'^\s*buildTypes\s*\{', multiLine: true);
    if (!buildTypesPattern.hasMatch(gradle)) {
      stderr.writeln(
        'ERROR: Could not find buildTypes { block in ${gradleFile.path}',
      );
      exit(1);
    }
    gradle = gradle.replaceFirst(buildTypesPattern, _signingConfigsBlock);
  }

  if (!gradle.contains('signingConfigs.getByName("release")')) {
    final debugSigningPattern = RegExp(
      r'^\s*signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
      multiLine: true,
    );
    if (!debugSigningPattern.hasMatch(gradle)) {
      stderr.writeln(
        'ERROR: Could not find debug signingConfig assignment in ${gradleFile.path}',
      );
      exit(1);
    }
    gradle = gradle.replaceFirst(
      debugSigningPattern,
      _releaseSigningAssignment,
    );
  }

  // Ensure minSdk >= 23 for androidx.input:input-motionprediction:1.0.1.
  if (gradle.contains('minSdk = flutter.minSdkVersion') &&
      !gradle.contains('maxOf(flutter.minSdkVersion, 23)')) {
    gradle = gradle.replaceFirst(
      'minSdk = flutter.minSdkVersion',
      'minSdk = maxOf(flutter.minSdkVersion, 23)',
    );
  }

  if (!gradle.contains('androidx.input:input-motionprediction')) {
    gradle = '''$gradle

dependencies {
    implementation("androidx.input:input-motionprediction:1.0.1")
}
''';
  }

  gradleFile.writeAsStringSync(gradle);

  var manifest = manifestFile.readAsStringSync();
  final labelPattern = RegExp(r'android:label="[^"]*"');
  if (!labelPattern.hasMatch(manifest)) {
    stderr.writeln(
      'ERROR: Could not find android:label in ${manifestFile.path}',
    );
    exit(1);
  }
  manifest = manifest.replaceFirst(labelPattern, 'android:label="$_appLabel"');
  manifestFile.writeAsStringSync(manifest);

  _configureMainActivity();

  stdout.writeln(
    'Configured Android project: applicationId=$_applicationId, label=$_appLabel, '
    'releaseSigning=${requireReleaseSigning ? 'required' : 'optional'}.',
  );
}

void _configureMainActivity() {
  final kotlinDir = Directory('android/app/src/main/kotlin');
  if (!kotlinDir.existsSync()) {
    stderr.writeln('ERROR: Directory not found: ${kotlinDir.path}');
    exit(1);
  }
  File? mainActivityFile;
  for (final entity in kotlinDir.listSync(recursive: true)) {
    if (entity is File && entity.uri.pathSegments.last == 'MainActivity.kt') {
      mainActivityFile = entity;
      break;
    }
  }
  if (mainActivityFile == null) {
    stderr.writeln('ERROR: MainActivity.kt not found under ${kotlinDir.path}');
    exit(1);
  }

  final existing = mainActivityFile.readAsStringSync();
  final pkgMatch = RegExp(r'^package\s+([^\r\n]+)', multiLine: true).firstMatch(existing);
  final packageLine = pkgMatch != null ? 'package ${pkgMatch.group(1)!.trim()}' : 'package $_applicationId';

  mainActivityFile.writeAsStringSync(_buildMainActivityKotlin(packageLine));
}

String _buildMainActivityKotlin(String packageLine) => '''$packageLine

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import androidx.input.motionprediction.MotionEventPredictor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val FLAG_CANCELED = 0x20
        private const val TOOL_TYPE_PALM = 5
    }

    private val pdfExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pdfFileLock = Any()
    private var stylusEventSink: EventChannel.EventSink? = null
    private var motionPredictor: MotionEventPredictor? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighestRefreshRate()
    }

    private fun requestHighestRefreshRate() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val activeDisplay = display ?: return
                val currentMode = activeDisplay.mode
                val bestMode = activeDisplay.supportedModes
                    .filter {
                        it.physicalWidth == currentMode.physicalWidth &&
                            it.physicalHeight == currentMode.physicalHeight
                    }
                    .maxByOrNull { it.refreshRate }
                if (bestMode != null && bestMode.refreshRate > currentMode.refreshRate) {
                    val params: WindowManager.LayoutParams = window.attributes
                    params.preferredDisplayModeId = bestMode.modeId
                    window.attributes = params
                }
            } catch (_: Throwable) {
                // Ignore if OEM blocks display mode override.
            }
        }
    }

    private fun ensurePredictor(): MotionEventPredictor? {
        if (motionPredictor != null) return motionPredictor
        return try {
            val view = window?.decorView ?: return null
            MotionEventPredictor.newInstance(view).also { motionPredictor = it }
        } catch (_: Throwable) {
            null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noted/pdf_renderer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "inspectPdf" -> {
                        val pdfBytes = call.argument<ByteArray>("pdfBytes")
                        if (pdfBytes == null || pdfBytes.isEmpty()) {
                            result.error("INVALID_ARGS", "Missing pdfBytes", null)
                            return@setMethodCallHandler
                        }
                        pdfExecutor.execute {
                            try {
                                val info = inspectPdfBytes(pdfBytes)
                                mainHandler.post { result.success(info) }
                            } catch (e: Throwable) {
                                mainHandler.post {
                                    result.error("PDF_INSPECT_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "renderPdfPage" -> {
                        val assetId = call.argument<String>("assetId") ?: "pdf"
                        val pdfBytes = call.argument<ByteArray>("pdfBytes")
                        val pageIndex = call.argument<Int>("pageIndex") ?: 0
                        val scale = call.argument<Double>("scale") ?: 2.0
                        val maxDim = (call.argument<Double>("maxDimension") ?: 2048.0).coerceIn(512.0, 4096.0)
                        if (pdfBytes == null || pdfBytes.isEmpty() || pageIndex < 0) {
                            result.error("INVALID_ARGS", "Invalid PDF render args", null)
                            return@setMethodCallHandler
                        }
                        pdfExecutor.execute {
                            try {
                                val pngBytes = renderPdfPageBytes(assetId, pdfBytes, pageIndex, scale, maxDim)
                                mainHandler.post { result.success(pngBytes) }
                            } catch (e: Throwable) {
                                mainHandler.post {
                                    result.error("PDF_RENDER_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noted/stylus_control")
            .setMethodCallHandler { call, result ->
                if (call.method == "getCapabilities") {
                    result.success(
                        mapOf(
                            "platformName" to "android-motionprediction",
                            "stylusDistinction" to "supported",
                            "pressure" to "unknown",
                            "tilt" to "unknown",
                            "orientation" to "unknown",
                            "hover" to "supported",
                            "hardwarePalmRejection" to "supported",
                            "primaryButton" to "unknown",
                            "secondaryButton" to "unknown",
                            "pencilDoubleTap" to "unsupported",
                            "pencilSqueeze" to "unsupported",
                            "predictedPoints" to "supported",
                            "coalescedPoints" to "supported",
                            "limitations" to listOf(
                                "noPencilDoubleTapOrSqueeze",
                                "pressureDependsOnHardwareAndOs",
                                "tiltDependsOnHardwareAndOs",
                                "penButtonsDependOnHardwareAndOs"
                            )
                        )
                    )
                } else {
                    result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "noted/stylus_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    stylusEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    stylusEventSink = null
                }
            })
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            val button = when (event.keyCode) {
                308 -> "primary"   // KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY
                309 -> "secondary" // KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY
                311 -> "eraserEnd" // KeyEvent.KEYCODE_STYLUS_BUTTON_TAIL
                else -> null
            }
            if (button != null) {
                emitStylusAction(button, event.eventTime * 1000L)
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            event.actionMasked == MotionEvent.ACTION_BUTTON_PRESS
        ) {
            when (event.actionButton) {
                MotionEvent.BUTTON_STYLUS_PRIMARY -> {
                    emitStylusAction("primary", event.eventTime * 1000L)
                    return true
                }
                MotionEvent.BUTTON_STYLUS_SECONDARY -> {
                    emitStylusAction("secondary", event.eventTime * 1000L)
                    return true
                }
            }
        }

        if (event.actionMasked == MotionEvent.ACTION_HOVER_MOVE && stylusEventSink != null) {
            val stylusIndex = findStylusPointerIndex(event)
            if (stylusIndex >= 0) {
                val device: InputDevice? = event.device
                val hasTilt = device?.getMotionRange(MotionEvent.AXIS_TILT, event.source) != null
                val hasOrient = device?.getMotionRange(MotionEvent.AXIS_ORIENTATION, event.source) != null
                val density = resources.displayMetrics.density.takeIf { it > 0f } ?: 1f
                val payload = HashMap<String, Any>()
                payload["type"] = "hover"
                payload["globalX"] = (event.getX(stylusIndex) / density).toDouble()
                payload["globalY"] = (event.getY(stylusIndex) / density).toDouble()
                payload["timestampUs"] = event.eventTime * 1000L
                if (hasTilt) {
                    payload["tiltRad"] = event.getAxisValue(MotionEvent.AXIS_TILT, stylusIndex).toDouble()
                }
                if (hasOrient) {
                    payload["orientationRad"] = event.getAxisValue(MotionEvent.AXIS_ORIENTATION, stylusIndex).toDouble()
                }
                emitEvent(payload)
            }
        }

        return super.dispatchGenericMotionEvent(event)
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            event.actionMasked == MotionEvent.ACTION_BUTTON_PRESS
        ) {
            when (event.actionButton) {
                MotionEvent.BUTTON_STYLUS_PRIMARY ->
                    emitStylusAction("primary", event.eventTime * 1000L)
                MotionEvent.BUTTON_STYLUS_SECONDARY ->
                    emitStylusAction("secondary", event.eventTime * 1000L)
            }
        }

        val actionMasked = event.actionMasked
        val hasPalm = (0 until event.pointerCount).any {
            event.getToolType(it) == TOOL_TYPE_PALM
        }
        val isCanceledPointer = actionMasked == MotionEvent.ACTION_CANCEL ||
            (actionMasked == MotionEvent.ACTION_POINTER_UP && (event.flags and FLAG_CANCELED) != 0)

        if (hasPalm || isCanceledPointer) {
            emitEvent(mapOf("type" to "palmCancel"))
            return super.dispatchTouchEvent(event)
        }

        val stylusIndex = findStylusPointerIndex(event)
        if (stylusIndex >= 0) {
            when (actionMasked) {
                MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                    try {
                        window?.decorView?.requestUnbufferedDispatch(event)
                    } catch (_: Throwable) {
                        // Ignore on unsupported devices.
                    }
                    ensurePredictor()?.record(event)
                }

                MotionEvent.ACTION_MOVE -> {
                    val predictor = ensurePredictor()
                    predictor?.record(event)
                    if (stylusEventSink != null) {
                        emitStylusBatch(event, stylusIndex, predictor)
                    }
                }

                MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                    emitEvent(mapOf("type" to "clearPredicted"))
                }
            }
        }

        return super.dispatchTouchEvent(event)
    }

    private fun findStylusPointerIndex(event: MotionEvent): Int {
        for (i in 0 until event.pointerCount) {
            val type = event.getToolType(i)
            if (type == MotionEvent.TOOL_TYPE_STYLUS || type == MotionEvent.TOOL_TYPE_ERASER) {
                return i
            }
        }
        return -1
    }

    private fun normalizePressure(
        rawPressure: Float,
        pressureRange: InputDevice.MotionRange?
    ): Double? {
        if (pressureRange == null || !rawPressure.isFinite()) return null
        val span = pressureRange.max - pressureRange.min
        if (!span.isFinite() || span <= 0f) return null
        return ((rawPressure - pressureRange.min) / span).coerceIn(0f, 1f).toDouble()
    }

    private fun emitStylusBatch(
        event: MotionEvent,
        stylusIndex: Int,
        predictor: MotionEventPredictor?
    ) {
        val density = resources.displayMetrics.density.takeIf { it > 0f } ?: 1f
        val device: InputDevice? = event.device
        val hasTilt = device?.getMotionRange(MotionEvent.AXIS_TILT, event.source) != null
        val hasOrient = device?.getMotionRange(MotionEvent.AXIS_ORIENTATION, event.source) != null
        val pressureRange = device?.getMotionRange(MotionEvent.AXIS_PRESSURE, event.source)

        val coalescedList = ArrayList<Map<String, Any>>(event.historySize)
        for (h in 0 until event.historySize) {
            val pt = HashMap<String, Any>()
            pt["globalX"] = (event.getHistoricalX(stylusIndex, h) / density).toDouble()
            pt["globalY"] = (event.getHistoricalY(stylusIndex, h) / density).toDouble()
            pt["timestampUs"] = event.getHistoricalEventTime(h) * 1000L
            normalizePressure(event.getHistoricalPressure(stylusIndex, h), pressureRange)?.let {
                pt["pressure"] = it
            }
            if (hasTilt) {
                pt["tiltRad"] = event.getHistoricalAxisValue(MotionEvent.AXIS_TILT, stylusIndex, h).toDouble()
            }
            if (hasOrient) {
                pt["orientationRad"] = event.getHistoricalAxisValue(MotionEvent.AXIS_ORIENTATION, stylusIndex, h).toDouble()
            }
            coalescedList.add(pt)
        }

        val predictedList = ArrayList<Map<String, Any>>()
        val predicted = try {
            predictor?.predict()
        } catch (_: Throwable) {
            null
        }
        if (predicted != null) {
            try {
                val pIdx = findStylusPointerIndex(predicted)
                if (pIdx >= 0) {
                    val pRange = predicted.device?.getMotionRange(MotionEvent.AXIS_PRESSURE, predicted.source)
                        ?: pressureRange
                    for (h in 0 until predicted.historySize) {
                        val pt = HashMap<String, Any>()
                        pt["globalX"] = (predicted.getHistoricalX(pIdx, h) / density).toDouble()
                        pt["globalY"] = (predicted.getHistoricalY(pIdx, h) / density).toDouble()
                        pt["timestampUs"] = predicted.getHistoricalEventTime(h) * 1000L
                        normalizePressure(predicted.getHistoricalPressure(pIdx, h), pRange)?.let {
                            pt["pressure"] = it
                        }
                        predictedList.add(pt)
                    }
                    val lastPt = HashMap<String, Any>()
                    lastPt["globalX"] = (predicted.getX(pIdx) / density).toDouble()
                    lastPt["globalY"] = (predicted.getY(pIdx) / density).toDouble()
                    lastPt["timestampUs"] = predicted.eventTime * 1000L
                    normalizePressure(predicted.getPressure(pIdx), pRange)?.let {
                        lastPt["pressure"] = it
                    }
                    predictedList.add(lastPt)
                }
            } finally {
                predicted.recycle()
            }
        }

        val payload = HashMap<String, Any>()
        payload["type"] = "coalesced"
        payload["points"] = coalescedList
        payload["predicted"] = predictedList
        if (hasTilt) {
            payload["latestTiltRad"] = event.getAxisValue(MotionEvent.AXIS_TILT, stylusIndex).toDouble()
        }
        if (hasOrient) {
            payload["latestOrientationRad"] = event.getAxisValue(MotionEvent.AXIS_ORIENTATION, stylusIndex).toDouble()
        }
        emitEvent(payload)
    }

    private fun emitStylusAction(button: String, timestampUs: Long) {
        emitEvent(
            mapOf(
                "type" to "action",
                "button" to button,
                "timestampUs" to timestampUs
            )
        )
    }

    private fun emitEvent(payload: Map<String, Any>) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            stylusEventSink?.success(payload)
        } else {
            mainHandler.post {
                stylusEventSink?.success(payload)
            }
        }
    }

    private fun inspectPdfBytes(pdfBytes: ByteArray): Map<String, Any> {
        val tempFile = File.createTempFile("noted_inspect_", ".pdf", cacheDir)
        try {
            tempFile.writeBytes(pdfBytes)
            ParcelFileDescriptor.open(tempFile, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                PdfRenderer(pfd).use { renderer ->
                    val count = renderer.pageCount
                    val boxes = ArrayList<Map<String, Double>>(count)
                    for (i in 0 until count) {
                        renderer.openPage(i).use { page ->
                            boxes.add(
                                mapOf(
                                    "widthPt" to page.width.toDouble(),
                                    "heightPt" to page.height.toDouble()
                                )
                            )
                        }
                    }
                    return mapOf(
                        "pageCount" to count,
                        "pageBoxes" to boxes
                    )
                }
            }
        } finally {
            tempFile.delete()
        }
    }

    private fun renderPdfPageBytes(
        assetId: String,
        pdfBytes: ByteArray,
        pageIndex: Int,
        requestedScale: Double,
        maxDim: Double
    ): ByteArray {
        val safeId = assetId.replace(Regex("[^a-zA-Z0-9_-]"), "_")
        val cachedFile = File(cacheDir, "pdf_\${safeId}_\${pdfBytes.size}.pdf")
        synchronized(pdfFileLock) {
            if (!cachedFile.exists() || cachedFile.length() != pdfBytes.size.toLong()) {
                cachedFile.writeBytes(pdfBytes)
            }
        }

        ParcelFileDescriptor.open(cachedFile, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
            PdfRenderer(pfd).use { renderer ->
                if (pageIndex < 0 || pageIndex >= renderer.pageCount) {
                    throw IllegalArgumentException("Page index \$pageIndex out of bounds")
                }
                renderer.openPage(pageIndex).use { page ->
                    val baseW = max(1, page.width)
                    val baseH = max(1, page.height)
                    val safeScale = requestedScale.coerceIn(0.5, 4.0)
                    val fitCap = maxDim / max(baseW, baseH).toDouble()
                    val finalScale = minOf(safeScale, fitCap).coerceAtLeast(0.25)

                    val bmpW = max(1, (baseW * finalScale).roundToInt())
                    val bmpH = max(1, (baseH * finalScale).roundToInt())
                    val bitmap = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
                    try {
                        val canvas = Canvas(bitmap)
                        canvas.drawColor(Color.WHITE)
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val out = ByteArrayOutputStream()
                        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                        return out.toByteArray()
                    } finally {
                        bitmap.recycle()
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        pdfExecutor.shutdownNow()
        super.onDestroy()
    }
}
''';
