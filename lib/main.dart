import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

void main() {
  runApp(const SpinopelvicApp());
}

class SpinopelvicApp extends StatelessWidget {
  const SpinopelvicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Spinopelvic Analyzer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const SpinopelvicHomePage(),
    );
  }
}

enum Phase {
  rotate,
  femoralLeft,
  femoralRight,
  femoralRadius,
  spinePoints,
  c7Points,
  done,
}

class Pt {
  double x;
  double y;
  Pt(this.x, this.y);
  Pt copy() => Pt(x, y);
  Offset toOffset() => Offset(x, y);
}

class MeasurementResult {
  final double pi;
  final double pt;
  final double ss;
  final double ll;
  final double? svaPx;
  final double? svaMm;
  final Pt s1Midpoint;
  final Pt hipAxisCenter;
  final Pt s1NormalDownUnit;
  final Pt? c7Midpoint;

  MeasurementResult({
    required this.pi,
    required this.pt,
    required this.ss,
    required this.ll,
    this.svaPx,
    this.svaMm,
    required this.s1Midpoint,
    required this.hipAxisCenter,
    required this.s1NormalDownUnit,
    this.c7Midpoint,
  });
}

class SpinopelvicHomePage extends StatefulWidget {
  const SpinopelvicHomePage({super.key});

  @override
  State<SpinopelvicHomePage> createState() =>
      _SpinopelvicHomePageState();
}

class _SpinopelvicHomePageState
    extends State<SpinopelvicHomePage> {
  Uint8List? _imageBytes;
  ui.Image? _uiImage;
  String? _imageName;

  final TextEditingController _patientIdController =
      TextEditingController();

  Phase _phase = Phase.rotate;

  Pt? _leftFemoralCenter;
  Pt? _rightFemoralCenter;
  double _commonFemoralRadius = 60.0;

  Pt? _s1Anterior;
  Pt? _s1Posterior;
  Pt? _l1Anterior;
  Pt? _l1Posterior;
  Pt? _c7Anterior;
  Pt? _c7Posterior;

  Pt? _scalePoint1;
  Pt? _scalePoint2;
  double? _scaleRealMm;
  double? _scalePxPerMm;
  bool _isSettingScale = false;
  int _scaleStep = 0;

  MeasurementResult? _measurement;
  _DragMode _dragMode = _DragMode.none;
  String? _radiusAnchor;

  bool _busy = false;
  String _statusText = 'Please select an image';

  static const List<String> _spinePointLabels = [
    'S1 anterior', 'S1 posterior',
    'L1 anterior', 'L1 posterior',
  ];
  static const List<String> _c7PointLabels = [
    'C7 anterior', 'C7 posterior',
  ];

  @override
  void dispose() {
    _patientIdController.dispose();
    super.dispose();
  }

  // ── Flip Horizontal ──────────────────────────────────────────
  Future<void> _flipImageHorizontal() async {
    if (_imageBytes == null) return;
    final decoded = img.decodeImage(_imageBytes!);
    if (decoded == null) return;
    final flipped = img.flipHorizontal(decoded);
    final encoded = Uint8List.fromList(img.encodePng(flipped));
    final uiImage = await _decodeUiImage(encoded);
    setState(() {
      _imageBytes = encoded;
      _uiImage = uiImage;
      _phase = Phase.rotate;
      _resetAllPoints();
      _statusText = 'Image flipped horizontally. Please reselect the femoral head centers.';
    });
  }

  // ── Scale Calibration ──────────────────────────────
  void _startScaleSetting() {
    setState(() {
      _isSettingScale = true;
      _scaleStep = 1;
      _scalePoint1 = null;
      _scalePoint2 = null;
      _scaleRealMm = null;
      _scalePxPerMm = null;
      _statusText = 'Scale calibration: click the start point of the reference line.';
    });
  }

  void _cancelScaleSetting() {
    setState(() {
      _isSettingScale = false;
      _scaleStep = 0;
      _scalePoint1 = null;
      _scalePoint2 = null;
      _statusText = 'Scale calibration was canceled.';
    });
  }

  Future<void> _handleScalePointClick(Pt p) async {
    if (_scaleStep == 1) {
      setState(() {
        _scalePoint1 = p;
        _scaleStep = 2;
        _statusText = 'Scale calibration: click the end point of the reference line.';
      });
    } else if (_scaleStep == 2) {
      setState(() {
        _scalePoint2 = p;
        _scaleStep = 3;
        _isSettingScale = false;
      });
      await _showScaleLengthDialog();
    }
  }

  Future<void> _showScaleLengthDialog() async {
    final controller = TextEditingController();
    final result = await showDialog<double>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Enter Reference Line Length'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_scalePoint1 != null && _scalePoint2 != null)
              Text(
                'Line length: ${_distance(_scalePoint1!, _scalePoint2!).toStringAsFixed(1)} px',
                style: const TextStyle(
                    fontSize: 13, color: Colors.grey),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Actual Length (mm)',
                hintText: 'e.g., 100',
                border: OutlineInputBorder(),
                suffixText: 'mm',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final val = double.tryParse(controller.text);
              if (val != null && val > 0) {
                Navigator.pop(ctx, val);
              }
            },
            child: const Text('Set'),
          ),
        ],
      ),
    );

    if (!mounted) return;

    if (result != null &&
        _scalePoint1 != null &&
        _scalePoint2 != null) {
      final pxDist = _distance(_scalePoint1!, _scalePoint2!);
      setState(() {
        _scaleRealMm = result;
        _scalePxPerMm = pxDist / result;
        _scaleStep = 3;
        _statusText =
            'Scale calibration completed: 1mm = ${_scalePxPerMm!.toStringAsFixed(2)} px';
        _measurement = _computeMeasurements();
      });
    } else {
      setState(() {
        _scalePoint1 = null;
        _scalePoint2 = null;
        _scaleStep = 0;
        _statusText = 'Scale calibration was canceled.';
      });
    }
  }

  void _clearScale() {
    setState(() {
      _scalePoint1 = null;
      _scalePoint2 = null;
      _scaleRealMm = null;
      _scalePxPerMm = null;
      _scaleStep = 0;
      _measurement = _computeMeasurements();
      _statusText = 'Scale calibration was reset.';
    });
  }

  void _recalcScale() {
    if (_scalePoint1 != null &&
        _scalePoint2 != null &&
        _scaleRealMm != null) {
      final pxDist = _distance(_scalePoint1!, _scalePoint2!);
      _scalePxPerMm = pxDist / _scaleRealMm!;
    }
  }

  // ── Image Selection ───────────────────────────────────
  Future<void> _pickImage() async {
    final typeGroup = XTypeGroup(
      label: 'images',
      extensions: ['png', 'jpg', 'jpeg', 'bmp'],
    );
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final uiImage = await _decodeUiImage(bytes);
    setState(() {
      _imageBytes = bytes;
      _uiImage = uiImage;
      _imageName = file.name;
      _phase = Phase.rotate;
      _resetAllPoints();
      _busy = false;
      _statusText = 'Adjust the rotation, then proceed to "Select Femoral Head Centers".';
    });
  }

  void _resetAllPoints() {
    _leftFemoralCenter = null;
    _rightFemoralCenter = null;
    _commonFemoralRadius = 60.0;
    _s1Anterior = null;
    _s1Posterior = null;
    _l1Anterior = null;
    _l1Posterior = null;
    _c7Anterior = null;
    _c7Posterior = null;
    _scalePoint1 = null;
    _scalePoint2 = null;
    _scaleRealMm = null;
    _scalePxPerMm = null;
    _scaleStep = 0;
    _isSettingScale = false;
    _measurement = null;
    _dragMode = _DragMode.none;
    _radiusAnchor = null;
  }

  Future<ui.Image> _decodeUiImage(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  Future<void> _rotateImage(int quarterTurns) async {
    if (_imageBytes == null) return;
    final decoded = img.decodeImage(_imageBytes!);
    if (decoded == null) return;
    img.Image rotated;
    final turns = ((quarterTurns % 4) + 4) % 4;
    if (turns == 1) {
      rotated = img.copyRotate(decoded, angle: 90);
    } else if (turns == 2) {
      rotated = img.copyRotate(decoded, angle: 180);
    } else if (turns == 3) {
      rotated = img.copyRotate(decoded, angle: 270);
    } else {
      rotated = decoded;
    }
    final encoded = Uint8List.fromList(img.encodePng(rotated));
    final uiImage = await _decodeUiImage(encoded);
    setState(() {
      _imageBytes = encoded;
      _uiImage = uiImage;
      _phase = Phase.rotate;
      _resetAllPoints();
      _statusText = 'Rotation adjusted. Please reselect the femoral head centers.';
    });
  }

  Future<void> _startFemoralCenterSelection() async {
    if (_uiImage == null) return;
    setState(() {
      _phase = Phase.femoralLeft;
      _leftFemoralCenter = null;
      _rightFemoralCenter = null;
      _measurement = null;
      _s1Anterior = null;
      _s1Posterior = null;
      _l1Anterior = null;
      _l1Posterior = null;
      _c7Anterior = null;
      _c7Posterior = null;
      _statusText = 'Click the left femoral head center.';
    });
  }

  Future<void> _startSpinePointInput() async {
    if (_leftFemoralCenter == null ||
        _rightFemoralCenter == null) return;
    setState(() {
      _phase = Phase.spinePoints;
      _statusText = 'Click S1 anterior.';
    });
  }

  Future<void> _startC7PointInput() async {
    if (_measurement == null) return;
    setState(() {
      _phase = Phase.c7Points;
      _c7Anterior = null;
      _c7Posterior = null;
      _statusText = 'Click C7 anterior.';
    });
  }

  void _skipC7() {
    setState(() {
      _phase = Phase.done;
      _statusText = 'Measurement completed';
    });
  }

  int get _selectedSpinePointCount {
    int count = 0;
    if (_s1Anterior != null) count++;
    if (_s1Posterior != null) count++;
    if (_l1Anterior != null) count++;
    if (_l1Posterior != null) count++;
    return count;
  }

  int get _selectedC7PointCount {
    int count = 0;
    if (_c7Anterior != null) count++;
    if (_c7Posterior != null) count++;
    return count;
  }

  String get _nextSpinePointLabel {
    final idx = _selectedSpinePointCount;
    if (idx >= _spinePointLabels.length) return 'done';
    return _spinePointLabels[idx];
  }

  String get _nextC7PointLabel {
    final idx = _selectedC7PointCount;
    if (idx >= _c7PointLabels.length) return 'done';
    return _c7PointLabels[idx];
  }

  Future<Pt?> _refinePoint(Pt roughPoint, String title) async {
    if (_uiImage == null) return roughPoint;
    return showDialog<Pt>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ZoomRefineDialog(
        image: _uiImage!,
        initialPoint: roughPoint,
        title: title,
      ),
    );
  }

  Future<void> _handleFemoralCenterClick(Pt roughPoint) async {
    if (_phase != Phase.femoralLeft &&
        _phase != Phase.femoralRight) return;
    final refined = await _refinePoint(
      roughPoint,
      _phase == Phase.femoralLeft
          ? 'Left femoral head center'
          : 'Right femoral head center',
    );
    final finalPoint = refined ?? roughPoint;
    if (!mounted) return;
    setState(() {
      if (_phase == Phase.femoralLeft) {
        _leftFemoralCenter = finalPoint;
        _phase = Phase.femoralRight;
        _statusText = 'Click the right femoral head center.';
      } else if (_phase == Phase.femoralRight) {
        _rightFemoralCenter = finalPoint;
        if (_leftFemoralCenter != null) {
          final estimatedRadius =
              _distance(_leftFemoralCenter!, _rightFemoralCenter!) / 4.0;
          _commonFemoralRadius = estimatedRadius.clamp(20.0, 120.0);
        }
        _phase = Phase.femoralRadius;
        _statusText =
            'Adjust the femoral head circle radius, then proceed to "Select Vertebral Endplates".';
      }
    });
  }

  Future<void> _handleSpinePointClick(Pt roughPoint) async {
    final refined =
        await _refinePoint(roughPoint, _nextSpinePointLabel);
    final finalPoint = refined ?? roughPoint;
    if (!mounted) return;
    setState(() {
      if (_s1Anterior == null) {
        _s1Anterior = finalPoint;
        _statusText = 'Click S1 posterior.';
      } else if (_s1Posterior == null) {
        _s1Posterior = finalPoint;
        _statusText = 'Click L1 anterior.';
      } else if (_l1Anterior == null) {
        _l1Anterior = finalPoint;
        _statusText = 'Click L1 posterior.';
      } else if (_l1Posterior == null) {
        _l1Posterior = finalPoint;
        _measurement = _computeMeasurements();
        _phase = Phase.done;
        _statusText =
            'Measurement completed. To measure SVA, click the "Input C7" button.';
      }
    });
  }

  Future<void> _handleC7PointClick(Pt roughPoint) async {
    final refined =
        await _refinePoint(roughPoint, _nextC7PointLabel);
    final finalPoint = refined ?? roughPoint;
    if (!mounted) return;
    setState(() {
      if (_c7Anterior == null) {
        _c7Anterior = finalPoint;
        _statusText = 'Click C7 posterior.';
      } else if (_c7Posterior == null) {
        _c7Posterior = finalPoint;
        _measurement = _computeMeasurements();
        _phase = Phase.done;
        _statusText = _scalePxPerMm != null
            ? 'Measurement completed (SVA converted to mm).'
            : 'Measurement completed (set the scale to convert SVA to mm).';
      }
    });
  }

  Future<void> _handleDonePhaseTap(Pt tapPoint) async {
    const double threshold = 30.0;
    Pt? targetPoint;
    String targetLabel = '';
    _DragMode targetMode = _DragMode.none;

    final candidates = <(Pt?, String, _DragMode)>[
      (_leftFemoralCenter,  'Left femoral center',  _DragMode.leftCenter),
      (_rightFemoralCenter, 'Right femoral center', _DragMode.rightCenter),
      (_s1Anterior,  'S1 anterior',   _DragMode.s1Anterior),
      (_s1Posterior, 'S1 posterior',  _DragMode.s1Posterior),
      (_l1Anterior,  'L1 anterior',   _DragMode.l1Anterior),
      (_l1Posterior, 'L1 posterior',  _DragMode.l1Posterior),
      (_c7Anterior,  'C7 anterior',   _DragMode.c7Anterior),
      (_c7Posterior, 'C7 posterior',  _DragMode.c7Posterior),
      (_scalePoint1, 'Scale point 1', _DragMode.scalePoint1),
      (_scalePoint2, 'Scale point 2', _DragMode.scalePoint2),
    ];

    double minDist = threshold;
    for (final (pt, label, mode) in candidates) {
      if (pt == null) continue;
      final d = _distance(tapPoint, pt);
      if (d < minDist) {
        minDist = d;
        targetPoint = pt;
        targetLabel = label;
        targetMode = mode;
      }
    }

    if (targetPoint == null || targetMode == _DragMode.none) return;

    final refined = await _refinePoint(targetPoint, targetLabel);
    if (!mounted || refined == null) return;

    setState(() {
      switch (targetMode) {
        case _DragMode.leftCenter:
          _leftFemoralCenter = refined; break;
        case _DragMode.rightCenter:
          _rightFemoralCenter = refined; break;
        case _DragMode.s1Anterior:
          _s1Anterior = refined; break;
        case _DragMode.s1Posterior:
          _s1Posterior = refined; break;
        case _DragMode.l1Anterior:
          _l1Anterior = refined; break;
        case _DragMode.l1Posterior:
          _l1Posterior = refined; break;
        case _DragMode.c7Anterior:
          _c7Anterior = refined; break;
        case _DragMode.c7Posterior:
          _c7Posterior = refined; break;
        case _DragMode.scalePoint1:
          _scalePoint1 = refined; _recalcScale(); break;
        case _DragMode.scalePoint2:
          _scalePoint2 = refined; _recalcScale(); break;
        default: break;
      }
      _measurement = _computeMeasurements();
    });
  }

  void _undoLastPoint() {
    setState(() {
      if (_phase == Phase.c7Points) {
        if (_c7Posterior != null) {
          _c7Posterior = null;
          _statusText = 'Click C7 posterior.';
        } else if (_c7Anterior != null) {
          _c7Anterior = null;
          _statusText = 'Click C7 anterior.';
        }
        return;
      }
      if (_phase == Phase.done) {
        if (_c7Posterior != null) {
          _c7Posterior = null;
          _c7Anterior = null;
          _measurement = _computeMeasurements();
          _statusText = 'C7 points were removed.';
          return;
        }
        if (_l1Posterior != null) {
          _l1Posterior = null;
        } else if (_l1Anterior != null) {
          _l1Anterior = null;
        } else if (_s1Posterior != null) {
          _s1Posterior = null;
        } else if (_s1Anterior != null) {
          _s1Anterior = null;
        }
        _measurement = null;
        _phase = Phase.spinePoints;
        _statusText = _selectedSpinePointCount == 0
            ? 'Click S1 anterior.'
            : 'Click $_nextSpinePointLabel.';
        return;
      }
      if (_phase == Phase.spinePoints) {
        if (_l1Posterior != null) {
          _l1Posterior = null;
        } else if (_l1Anterior != null) {
          _l1Anterior = null;
        } else if (_s1Posterior != null) {
          _s1Posterior = null;
        } else if (_s1Anterior != null) {
          _s1Anterior = null;
        }
        _measurement = null;
        _statusText = _selectedSpinePointCount == 0
            ? 'Click S1 anterior.'
            : 'Click $_nextSpinePointLabel.';
        return;
      }
      if (_phase == Phase.femoralRadius) {
        _rightFemoralCenter = null;
        _phase = Phase.femoralRight;
        _statusText = 'Click the right femoral head center.';
        return;
      }
      if (_phase == Phase.femoralRight) {
        _leftFemoralCenter = null;
        _phase = Phase.femoralLeft;
        _statusText = 'Click the left femoral head center.';
        return;
      }
      if (_phase == Phase.femoralLeft) {
        _leftFemoralCenter = null;
        _rightFemoralCenter = null;
        _statusText = 'Click the left femoral head center.';
      }
    });
  }

  Future<void> _saveResultImage() async {
    if (_uiImage == null) return;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final painter = SpinopelvicPainter(
      image: _uiImage!,
      leftCenter: _leftFemoralCenter,
      rightCenter: _rightFemoralCenter,
      commonRadius: _commonFemoralRadius,
      s1Anterior: _s1Anterior,
      s1Posterior: _s1Posterior,
      l1Anterior: _l1Anterior,
      l1Posterior: _l1Posterior,
      c7Anterior: _c7Anterior,
      c7Posterior: _c7Posterior,
      scalePoint1: _scalePoint1,
      scalePoint2: _scalePoint2,
      scaleRealMm: _scaleRealMm,
      scalePxPerMm: _scalePxPerMm,
      result: _measurement,
      phase: Phase.done,
    );
    final size = Size(
      _uiImage!.width.toDouble(),
      _uiImage!.height.toDouble(),
    );
    painter.paint(canvas, size);
    final picture = recorder.endRecording();
    final rendered =
        await picture.toImage(_uiImage!.width, _uiImage!.height);
    final byteData =
        await rendered.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return;
    final suggestedName =
        'spinopelvic_result_${DateTime.now().millisecondsSinceEpoch}.png';
    final savePath = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: [
        const XTypeGroup(label: 'png', extensions: ['png'])
      ],
    );
    if (savePath == null) return;
    await File(savePath.path)
        .writeAsBytes(byteData.buffer.asUint8List());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved: ${savePath.path}')),
    );
  }

  Future<void> _saveCsvResult() async {
    if (_measurement == null) return;
    final now = DateTime.now();
    final timestamp =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    final patientId = _patientIdController.text.trim();
    final rows = <List<String>>[
      [
        'patient_id', 'image_name', 'saved_at',
        'PI_deg', 'PT_deg', 'SS_deg', 'LL_deg',
        'SVA_px', 'SVA_mm',
        'scale_px_per_mm', 'scale_real_mm',
        'scale_p1_x', 'scale_p1_y',
        'scale_p2_x', 'scale_p2_y',
        'left_femoral_x', 'left_femoral_y',
        'right_femoral_x', 'right_femoral_y',
        'common_femoral_radius',
        'S1_anterior_x', 'S1_anterior_y',
        'S1_posterior_x', 'S1_posterior_y',
        'L1_anterior_x', 'L1_anterior_y',
        'L1_posterior_x', 'L1_posterior_y',
        'C7_anterior_x', 'C7_anterior_y',
        'C7_posterior_x', 'C7_posterior_y',
      ],
      [
        patientId, _imageName ?? '', timestamp,
        _measurement!.pi.toStringAsFixed(2),
        _measurement!.pt.toStringAsFixed(2),
        _measurement!.ss.toStringAsFixed(2),
        _measurement!.ll.toStringAsFixed(2),
        _measurement!.svaPx?.toStringAsFixed(2) ?? '',
        _measurement!.svaMm?.toStringAsFixed(2) ?? '',
        _scalePxPerMm?.toStringAsFixed(4) ?? '',
        _scaleRealMm?.toStringAsFixed(2) ?? '',
        _scalePoint1?.x.toStringAsFixed(2) ?? '',
        _scalePoint1?.y.toStringAsFixed(2) ?? '',
        _scalePoint2?.x.toStringAsFixed(2) ?? '',
        _scalePoint2?.y.toStringAsFixed(2) ?? '',
        _leftFemoralCenter?.x.toStringAsFixed(2) ?? '',
        _leftFemoralCenter?.y.toStringAsFixed(2) ?? '',
        _rightFemoralCenter?.x.toStringAsFixed(2) ?? '',
        _rightFemoralCenter?.y.toStringAsFixed(2) ?? '',
        _commonFemoralRadius.toStringAsFixed(2),
        _s1Anterior?.x.toStringAsFixed(2) ?? '',
        _s1Anterior?.y.toStringAsFixed(2) ?? '',
        _s1Posterior?.x.toStringAsFixed(2) ?? '',
        _s1Posterior?.y.toStringAsFixed(2) ?? '',
        _l1Anterior?.x.toStringAsFixed(2) ?? '',
        _l1Anterior?.y.toStringAsFixed(2) ?? '',
        _l1Posterior?.x.toStringAsFixed(2) ?? '',
        _l1Posterior?.y.toStringAsFixed(2) ?? '',
        _c7Anterior?.x.toStringAsFixed(2) ?? '',
        _c7Anterior?.y.toStringAsFixed(2) ?? '',
        _c7Posterior?.x.toStringAsFixed(2) ?? '',
        _c7Posterior?.y.toStringAsFixed(2) ?? '',
      ],
    ];
    final csv =
        rows.map((row) => row.map(_csvEscape).join(',')).join('\r\n');
    final bom = Uint8List.fromList([0xEF, 0xBB, 0xBF]);
    final body = Uint8List.fromList(csv.codeUnits);
    final bytes = Uint8List.fromList([...bom, ...body]);
    final safeId = patientId.isEmpty
        ? 'noid'
        : patientId.replaceAll(RegExp(r'[\\/:*?"<>| ]'), '_');
    final suggestedName =
        'spinopelvic_${safeId}_'
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}.csv';
    final savePath = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: [
        const XTypeGroup(label: 'csv', extensions: ['csv'])
      ],
    );
    if (savePath == null) return;
    await File(savePath.path).writeAsBytes(bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('CSV saved: ${savePath.path}')),
    );
  }

  String _csvEscape(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  MeasurementResult? _computeMeasurements() {
    if (_leftFemoralCenter == null ||
        _rightFemoralCenter == null ||
        _s1Anterior == null ||
        _s1Posterior == null ||
        _l1Anterior == null ||
        _l1Posterior == null) {
      return null;
    }
    final hipAxis =
        _midpoint(_leftFemoralCenter!, _rightFemoralCenter!);
    final s1Mid = _midpoint(_s1Anterior!, _s1Posterior!);
    final s1Vec = Pt(
      _s1Posterior!.x - _s1Anterior!.x,
      _s1Posterior!.y - _s1Anterior!.y,
    );
    Pt s1Normal = Pt(-s1Vec.y, s1Vec.x);
    final norm =
        math.sqrt(s1Normal.x * s1Normal.x + s1Normal.y * s1Normal.y);
    if (norm > 0) s1Normal = Pt(s1Normal.x / norm, s1Normal.y / norm);
    if (s1Normal.y < 0) s1Normal = Pt(-s1Normal.x, -s1Normal.y);
    final pelvisLine =
        Pt(hipAxis.x - s1Mid.x, hipAxis.y - s1Mid.y);
    final verticalUp = Pt(0, -1);
    final horizontal = Pt(1, 0);
    final pi = _acuteAngle(pelvisLine, s1Normal);
    final pt = _acuteAngle(pelvisLine, verticalUp);
    final ss = _acuteAngle(s1Vec, horizontal);
    final ll = _cobbAngle(
        _l1Anterior!, _l1Posterior!, _s1Anterior!, _s1Posterior!);

    double? svaPx;
    double? svaMm;
    Pt? c7Mid;
    if (_c7Anterior != null && _c7Posterior != null) {
      c7Mid = _midpoint(_c7Anterior!, _c7Posterior!);
      svaPx = c7Mid.x - _s1Posterior!.x;
      if (_scalePxPerMm != null && _scalePxPerMm! > 0) {
        svaMm = svaPx / _scalePxPerMm!;
      }
    }

    return MeasurementResult(
      pi: pi, pt: pt, ss: ss, ll: ll,
      svaPx: svaPx, svaMm: svaMm,
      s1Midpoint: s1Mid,
      hipAxisCenter: hipAxis,
      s1NormalDownUnit: s1Normal,
      c7Midpoint: c7Mid,
    );
  }

  Pt _midpoint(Pt a, Pt b) =>
      Pt((a.x + b.x) / 2, (a.y + b.y) / 2);

  double _acuteAngle(Pt v1, Pt v2) {
    final n1 = math.sqrt(v1.x * v1.x + v1.y * v1.y);
    final n2 = math.sqrt(v2.x * v2.x + v2.y * v2.y);
    if (n1 == 0 || n2 == 0) return 0;
    double cosTheta =
        (v1.x * v2.x + v1.y * v2.y) / (n1 * n2);
    cosTheta = cosTheta.clamp(-1.0, 1.0);
    double angle = math.acos(cosTheta) * 180 / math.pi;
    if (angle > 90) angle = 180 - angle;
    return angle;
  }

  double _lineAngle(Pt a, Pt b) =>
      math.atan2(b.y - a.y, b.x - a.x) * 180 / math.pi;

  double _normalizeAngle180(double angle) {
    while (angle <= -180) angle += 360;
    while (angle > 180) angle -= 360;
    return angle;
  }

  double _cobbAngle(Pt p1, Pt p2, Pt p3, Pt p4) {
    final a1 = _lineAngle(p1, p2);
    final a2 = _lineAngle(p3, p4);
    double diff = (_normalizeAngle180(a1 - a2)).abs();
    if (diff > 180) diff = 360 - diff;
    if (diff > 90) diff = 180 - diff;
    return diff;
  }

  _HandleHit _hitTestHandle(Pt p) {
    if (_leftFemoralCenter != null) {
      if (_distance(p, _leftFemoralCenter!) < 12)
        return _HandleHit.leftCenter;
      final lh = Pt(
          _leftFemoralCenter!.x + _commonFemoralRadius,
          _leftFemoralCenter!.y);
      if (_distance(p, lh) < 12) return _HandleHit.leftRadius;
    }
    if (_rightFemoralCenter != null) {
      if (_distance(p, _rightFemoralCenter!) < 12)
        return _HandleHit.rightCenter;
      final rh = Pt(
          _rightFemoralCenter!.x + _commonFemoralRadius,
          _rightFemoralCenter!.y);
      if (_distance(p, rh) < 12) return _HandleHit.rightRadius;
    }
    return _HandleHit.none;
  }

  _DragMode _hitTestLandmark(Pt p) {
    const double threshold = 20.0;
    if (_leftFemoralCenter != null) {
      final lh = Pt(
          _leftFemoralCenter!.x + _commonFemoralRadius,
          _leftFemoralCenter!.y);
      if (_distance(p, lh) < threshold)
        return _DragMode.leftRadiusHandle;
    }
    if (_rightFemoralCenter != null) {
      final rh = Pt(
          _rightFemoralCenter!.x + _commonFemoralRadius,
          _rightFemoralCenter!.y);
      if (_distance(p, rh) < threshold)
        return _DragMode.rightRadiusHandle;
    }
    if (_leftFemoralCenter != null &&
        _distance(p, _leftFemoralCenter!) < threshold)
      return _DragMode.leftCenter;
    if (_rightFemoralCenter != null &&
        _distance(p, _rightFemoralCenter!) < threshold)
      return _DragMode.rightCenter;
    if (_s1Anterior != null &&
        _distance(p, _s1Anterior!) < threshold)
      return _DragMode.s1Anterior;
    if (_s1Posterior != null &&
        _distance(p, _s1Posterior!) < threshold)
      return _DragMode.s1Posterior;
    if (_l1Anterior != null &&
        _distance(p, _l1Anterior!) < threshold)
      return _DragMode.l1Anterior;
    if (_l1Posterior != null &&
        _distance(p, _l1Posterior!) < threshold)
      return _DragMode.l1Posterior;
    if (_c7Anterior != null &&
        _distance(p, _c7Anterior!) < threshold)
      return _DragMode.c7Anterior;
    if (_c7Posterior != null &&
        _distance(p, _c7Posterior!) < threshold)
      return _DragMode.c7Posterior;
    if (_scalePoint1 != null &&
        _distance(p, _scalePoint1!) < threshold)
      return _DragMode.scalePoint1;
    if (_scalePoint2 != null &&
        _distance(p, _scalePoint2!) < threshold)
      return _DragMode.scalePoint2;
    return _DragMode.none;
  }

  double _distance(Pt a, Pt b) => math.sqrt(
      (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

  Pt _localPointToImagePoint(Offset localPosition) {
    if (_uiImage == null)
      return Pt(localPosition.dx, localPosition.dy);
    final w = _uiImage!.width.toDouble();
    final h = _uiImage!.height.toDouble();
    return Pt(
      localPosition.dx.clamp(0.0, w - 1),
      localPosition.dy.clamp(0.0, h - 1),
    );
  }

  void _onPanStart(DragStartDetails details) {
    if (_uiImage == null) return;
    final p = _localPointToImagePoint(details.localPosition);
    if (_phase == Phase.done) {
      setState(() { _dragMode = _hitTestLandmark(p); });
      return;
    }
    if (_phase != Phase.femoralRadius) return;
    final hit = _hitTestHandle(p);
    switch (hit) {
      case _HandleHit.leftCenter:
        _dragMode = _DragMode.leftCenter; break;
      case _HandleHit.rightCenter:
        _dragMode = _DragMode.rightCenter; break;
      case _HandleHit.leftRadius:
        _dragMode = _DragMode.radius; _radiusAnchor = 'left'; break;
      case _HandleHit.rightRadius:
        _dragMode = _DragMode.radius; _radiusAnchor = 'right'; break;
      case _HandleHit.none:
        _dragMode = _DragMode.none; break;
    }
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_uiImage == null) return;
    final p = _localPointToImagePoint(details.localPosition);

    if (_phase == Phase.done) {
      setState(() {
        switch (_dragMode) {
          case _DragMode.leftCenter:
            _leftFemoralCenter = p; break;
          case _DragMode.rightCenter:
            _rightFemoralCenter = p; break;
          case _DragMode.s1Anterior:
            _s1Anterior = p; break;
          case _DragMode.s1Posterior:
            _s1Posterior = p; break;
          case _DragMode.l1Anterior:
            _l1Anterior = p; break;
          case _DragMode.l1Posterior:
            _l1Posterior = p; break;
          case _DragMode.c7Anterior:
            _c7Anterior = p; break;
          case _DragMode.c7Posterior:
            _c7Posterior = p; break;
          case _DragMode.scalePoint1:
            _scalePoint1 = p; _recalcScale(); break;
          case _DragMode.scalePoint2:
            _scalePoint2 = p; _recalcScale(); break;
          case _DragMode.leftRadiusHandle:
            if (_leftFemoralCenter != null) {
              _commonFemoralRadius = math.max(
                  10, _distance(p, _leftFemoralCenter!));
            }
            break;
          case _DragMode.rightRadiusHandle:
            if (_rightFemoralCenter != null) {
              _commonFemoralRadius = math.max(
                  10, _distance(p, _rightFemoralCenter!));
            }
            break;
          default: return;
        }
        _measurement = _computeMeasurements();
      });
      return;
    }

    if (_phase != Phase.femoralRadius) return;
    setState(() {
      if (_dragMode == _DragMode.leftCenter &&
          _leftFemoralCenter != null) {
        _leftFemoralCenter = p;
      } else if (_dragMode == _DragMode.rightCenter &&
          _rightFemoralCenter != null) {
        _rightFemoralCenter = p;
      } else if (_dragMode == _DragMode.radius) {
        if (_radiusAnchor == 'left' && _leftFemoralCenter != null) {
          _commonFemoralRadius =
              math.max(10, _distance(p, _leftFemoralCenter!));
        } else if (_radiusAnchor == 'right' &&
            _rightFemoralCenter != null) {
          _commonFemoralRadius =
              math.max(10, _distance(p, _rightFemoralCenter!));
        }
      }
    });
  }

  void _onPanEnd(DragEndDetails details) {
    setState(() {
      _dragMode = _DragMode.none;
      _radiusAnchor = null;
    });
  }

  void _onTapUp(TapUpDetails details) {
    if (_uiImage == null) return;
    final p = _localPointToImagePoint(details.localPosition);
    if (_isSettingScale) {
      _handleScalePointClick(p);
      return;
    }
    if (_phase == Phase.femoralLeft ||
        _phase == Phase.femoralRight) {
      _handleFemoralCenterClick(p);
      return;
    }
    if (_phase == Phase.spinePoints) {
      _handleSpinePointClick(p);
      return;
    }
    if (_phase == Phase.c7Points) {
      _handleC7PointClick(p);
      return;
    }
    if (_phase == Phase.done) {
      _handleDonePhaseTap(p);
    }
  }

  String _phaseLabel() {
    if (_isSettingScale) return 'Scale Calibration';
    switch (_phase) {
      case Phase.rotate:        return 'Phase 1: Rotation';
      case Phase.femoralLeft:   return 'Phase 2: Left femoral head';
      case Phase.femoralRight:  return 'Phase 3: Right femoral head';
      case Phase.femoralRadius: return 'Phase 4: Femoral radius';
      case Phase.spinePoints:   return 'Phase 5: S1 / L1 points';
      case Phase.c7Points:      return 'Phase 6: C7 points (SVA)';
      case Phase.done:          return 'Phase 7: Results';
    }
  }

  Widget _metricCard(String title, String value,
      {Color? color}) {
    return Card(
      child: SizedBox(
        width: 100,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              vertical: 12, horizontal: 8),
          child: Column(
            children: [
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(value,
                  style: TextStyle(
                      fontSize: 18,
                      color: color,
                      fontWeight: color != null
                          ? FontWeight.bold
                          : FontWeight.normal)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = _uiImage;
    final hasScale = _scalePxPerMm != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Spinopelvic Analyzer')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton(
                  onPressed: _busy ? null : _pickImage,
                  child: const Text('Select Image'),
                ),
                ElevatedButton(
                  onPressed: image == null || _busy
                      ? null : () => _rotateImage(3),
                  child: const Text('Rotate 90° Left'),
                ),
                ElevatedButton(
                  onPressed: image == null || _busy
                      ? null : () => _rotateImage(1),
                  child: const Text('Rotate 90° Right'),
                ),
                ElevatedButton(
                  onPressed: image == null || _busy
                      ? null : () => _rotateImage(2),
                  child: const Text('Rotate 180°'),
                ),
                ElevatedButton(
                  onPressed: image == null || _busy
                      ? null : _flipImageHorizontal,
                  child: const Text('Flip Horizontal'),
                ),
                ElevatedButton(
                  onPressed: image == null || _busy
                      ? null : _startFemoralCenterSelection,
                  child: const Text('Select Femoral Head Centers'),
                ),
                ElevatedButton(
                  onPressed:
                      (_phase == Phase.femoralRadius && !_busy)
                          ? _startSpinePointInput : null,
                  child: const Text('Select Vertebral Endplates'),
                ),
                ElevatedButton(
                  onPressed: (((_phase == Phase.femoralLeft) ||
                              (_phase == Phase.femoralRight) ||
                              (_phase == Phase.femoralRadius) ||
                              (_phase == Phase.spinePoints) ||
                              (_phase == Phase.c7Points) ||
                              (_phase == Phase.done)) &&
                          (_leftFemoralCenter != null ||
                              _rightFemoralCenter != null ||
                              _s1Anterior != null ||
                              _s1Posterior != null ||
                              _l1Anterior != null ||
                              _l1Posterior != null ||
                              _c7Anterior != null ||
                              _c7Posterior != null) &&
                          !_busy)
                      ? _undoLastPoint : null,
                  child: const Text('Undo'),
                ),
                ElevatedButton(
                  onPressed: (_phase == Phase.done &&
                          _measurement != null && !_busy)
                      ? _startC7PointInput : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Input C7 (SVA)'),
                ),
                if (!_isSettingScale)
                  ElevatedButton(
                    onPressed: image == null ? null : _startScaleSetting,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: hasScale
                          ? Colors.orange
                          : Colors.orange.shade300,
                      foregroundColor: Colors.white,
                    ),
                    child: Text(hasScale ? 'Recalibrate Scale' : 'Scale Calibration'),
                  )
                else
                  ElevatedButton(
                    onPressed: _cancelScaleSetting,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Cancel Calibration'),
                  ),
                if (hasScale)
                  ElevatedButton(
                    onPressed: _clearScale,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.grey,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Reset Scale'),
                  ),
                ElevatedButton(
                  onPressed: (_measurement != null && !_busy)
                      ? _saveResultImage : null,
                  child: const Text('Save Result Image'),
                ),
                ElevatedButton(
                  onPressed: (_measurement != null && !_busy)
                      ? _saveCsvResult : null,
                  child: const Text('Save CSV'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_phaseLabel()}  |  $_statusText',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          if (_isSettingScale)
            Container(
              width: double.infinity,
              color: Colors.orange.shade50,
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 6),
              child: Text(
                _scaleStep == 1
                    ? '📏 Click the start point of the reference line.'
                    : '📏 Click the end point of the reference line.',
                style: const TextStyle(
                    fontSize: 13,
                    color: Colors.orange,
                    fontWeight: FontWeight.w600),
              ),
            ),
          if (hasScale && !_isSettingScale)
            Container(
              width: double.infinity,
              color: Colors.orange.shade50,
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 4),
              child: Text(
                '📏 Scale: ${_scaleRealMm!.toStringAsFixed(1)}mm = '
                '${_distance(_scalePoint1!, _scalePoint2!).toStringAsFixed(1)}px '
                '（1mm = ${_scalePxPerMm!.toStringAsFixed(2)}px）',
                style: const TextStyle(
                    fontSize: 12, color: Colors.orange),
              ),
            ),
          if (_phase == Phase.c7Points)
            Container(
              width: double.infinity,
              color: Colors.teal.shade50,
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '💡 Click the anterior and posterior edges of C7 in order. SVA = horizontal distance between the C7 midpoint and the posterior edge of S1.',
                      style: TextStyle(
                          fontSize: 12, color: Colors.teal),
                    ),
                  ),
                  TextButton(
                    onPressed: _skipC7,
                    child: const Text('Skip',
                        style: TextStyle(color: Colors.teal)),
                  ),
                ],
              ),
            ),
          if (_phase == Phase.done)
            Container(
              width: double.infinity,
              color: Colors.deepPurple.shade50,
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 4),
              child: const Text(
                '💡 Click a point to refine it in zoom view. Drag to move. White handle adjusts femoral head size. Scale points can also be dragged.',
                style: TextStyle(
                    fontSize: 12, color: Colors.deepPurple),
              ),
            ),
          Expanded(
            child: image == null
                ? const Center(child: Text('Please select an image'))
                : Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: Scrollbar(
                          thumbVisibility: true,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Scrollbar(
                              thumbVisibility: true,
                              notificationPredicate: (n) =>
                                  n.depth == 1,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.vertical,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: _onTapUp,
                                  onPanStart: _onPanStart,
                                  onPanUpdate: _onPanUpdate,
                                  onPanEnd: _onPanEnd,
                                  child: SizedBox(
                                    width: image.width.toDouble(),
                                    height: image.height.toDouble(),
                                    child: CustomPaint(
                                      painter: SpinopelvicPainter(
                                        image: image,
                                        leftCenter: _leftFemoralCenter,
                                        rightCenter: _rightFemoralCenter,
                                        commonRadius: _commonFemoralRadius,
                                        s1Anterior: _s1Anterior,
                                        s1Posterior: _s1Posterior,
                                        l1Anterior: _l1Anterior,
                                        l1Posterior: _l1Posterior,
                                        c7Anterior: _c7Anterior,
                                        c7Posterior: _c7Posterior,
                                        scalePoint1: _scalePoint1,
                                        scalePoint2: _scalePoint2,
                                        scaleRealMm: _scaleRealMm,
                                        scalePxPerMm: _scalePxPerMm,
                                        result: _measurement,
                                        phase: _phase,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: 340,
                        color: Colors.grey.shade100,
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              const Text('Patient ID',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _patientIdController,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  hintText: 'e.g., case001',
                                ),
                              ),
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: hasScale
                                      ? Colors.orange.shade50
                                      : Colors.grey.shade200,
                                  borderRadius:
                                      BorderRadius.circular(8),
                                  border: Border.all(
                                    color: hasScale
                                        ? Colors.orange
                                        : Colors.grey,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '📏 Scale Calibration',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: hasScale
                                              ? Colors.orange
                                              : Colors.grey),
                                    ),
                                    const SizedBox(height: 4),
                                    if (hasScale) ...[
                                      Text(
                                        'Reference length: ${_scaleRealMm!.toStringAsFixed(1)} mm',
                                        style: const TextStyle(
                                            fontSize: 12),
                                      ),
                                      Text(
                                        'Ratio: ${_scalePxPerMm!.toStringAsFixed(2)} px/mm',
                                        style: const TextStyle(
                                            fontSize: 12),
                                      ),
                                    ] else
                                      const Text(
                                        'Not calibrated (SVA is shown in pixels)\nUse the \"Scale Calibration\" button to set it.',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(_phaseLabel(),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              if (_phase == Phase.femoralLeft)
                                const Text('Next: left femoral head center'),
                              if (_phase == Phase.femoralRight)
                                const Text('Next: right femoral head center'),
                              if (_phase == Phase.femoralRadius) ...[
                                Text(
                                    'Radius: ${_commonFemoralRadius.toStringAsFixed(1)}'),
                                const SizedBox(height: 4),
                                const Text('Drag red cross: move center'),
                                const Text('Drag white handle: adjust radius'),
                              ],
                              if (_phase == Phase.spinePoints)
                                Text('Next: $_nextSpinePointLabel'),
                              if (_phase == Phase.c7Points) ...[
                                Text('Next: $_nextC7PointLabel'),
                                const SizedBox(height: 4),
                                const Text(
                                  'Click C7 anterior, then C7 posterior.',
                                  style: TextStyle(
                                      color: Colors.teal,
                                      fontSize: 12),
                                ),
                              ],
                              if (_phase == Phase.done) ...[
                                const Text(
                                  'Click: refine in zoom view\n'
                                  'Drag: move point\n'
                                  'White handle: femoral head size',
                                  style: TextStyle(
                                      color: Colors.deepPurple,
                                      fontSize: 12),
                                ),
                                Text(
                                  'Femoral head radius: ${_commonFemoralRadius.toStringAsFixed(1)}',
                                  style: const TextStyle(
                                      fontSize: 12),
                                ),
                              ],
                              const SizedBox(height: 16),
                              if (_measurement != null) ...[
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _metricCard('PI',
                                        '${_measurement!.pi.toStringAsFixed(1)}°'),
                                    _metricCard('PT',
                                        '${_measurement!.pt.toStringAsFixed(1)}°'),
                                    _metricCard('SS',
                                        '${_measurement!.ss.toStringAsFixed(1)}°'),
                                    _metricCard('LL',
                                        '${_measurement!.ll.toStringAsFixed(1)}°'),
                                  ],
                                ),
                                if (_measurement!.svaPx != null) ...[
                                  const SizedBox(height: 8),
                                  const Divider(),
                                  const Text('SVA',
                                      style: TextStyle(
                                          fontWeight:
                                              FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  if (_measurement!.svaMm != null) ...[
                                    _metricCard(
                                      'SVA',
                                      '${_measurement!.svaMm!.toStringAsFixed(1)}mm',
                                      color: _measurement!.svaMm! > 50
                                          ? Colors.red
                                          : _measurement!.svaMm! < 0
                                              ? Colors.blue
                                              : Colors.green,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '(${_measurement!.svaPx!.toStringAsFixed(1)}px)',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _measurement!.svaMm! > 50
                                          ? '⚠ Positive sagittal imbalance'
                                          : _measurement!.svaMm! < 0
                                              ? '← Posterior displacement'
                                              : '✓ Within normal range',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: _measurement!.svaMm! > 50
                                            ? Colors.red
                                            : _measurement!.svaMm! < 0
                                                ? Colors.blue
                                                : Colors.green,
                                      ),
                                    ),
                                  ] else ...[
                                    _metricCard(
                                      'SVA',
                                      '${_measurement!.svaPx!.toStringAsFixed(1)}px',
                                      color: Colors.grey,
                                    ),
                                    const Text(
                                      'Scale calibration is required for mm conversion.',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: Colors.grey),
                                    ),
                                  ],
                                ],
                                const SizedBox(height: 12),
                                const Text(
                                  'PI: Angle between the S1 perpendicular and the hip axis line\n'
                                  'PT: Angle between the hip axis line and the vertical line\n'
                                  'SS: Angle between the S1 endplate and the horizontal line\n'
                                  'LL: Cobb angle between the L1 and S1 endplates\n'
                                  'SVA: Horizontal distance between the C7 midpoint and the posterior edge of S1',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

// ── enum ──────────────────────────────────────────────
enum _DragMode {
  none,
  leftCenter,
  rightCenter,
  radius,
  s1Anterior,
  s1Posterior,
  l1Anterior,
  l1Posterior,
  c7Anterior,
  c7Posterior,
  leftRadiusHandle,
  rightRadiusHandle,
  scalePoint1,
  scalePoint2,
}

enum _HandleHit {
  none,
  leftCenter,
  rightCenter,
  leftRadius,
  rightRadius,
}

// ── Painter ───────────────────────────────────────────
class SpinopelvicPainter extends CustomPainter {
  final ui.Image image;
  final Pt? leftCenter;
  final Pt? rightCenter;
  final double commonRadius;
  final Pt? s1Anterior;
  final Pt? s1Posterior;
  final Pt? l1Anterior;
  final Pt? l1Posterior;
  final Pt? c7Anterior;
  final Pt? c7Posterior;
  final Pt? scalePoint1;
  final Pt? scalePoint2;
  final double? scaleRealMm;
  final double? scalePxPerMm;
  final MeasurementResult? result;
  final Phase phase;

  SpinopelvicPainter({
    required this.image,
    required this.leftCenter,
    required this.rightCenter,
    required this.commonRadius,
    required this.s1Anterior,
    required this.s1Posterior,
    required this.l1Anterior,
    required this.l1Posterior,
    required this.c7Anterior,
    required this.c7Posterior,
    required this.scalePoint1,
    required this.scalePoint2,
    required this.scaleRealMm,
    required this.scalePxPerMm,
    required this.result,
    required this.phase,
  });

  // The canvas is passed as an argument to the paint method
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImage(image, Offset.zero, Paint());

    final circlePaint = Paint()
      ..color = Colors.green
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final centerPaint = Paint()
      ..color = Colors.red
      ..strokeWidth = 2;
    final handlePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final pointPaint = Paint()
      ..color = Colors.yellow
      ..style = PaintingStyle.fill;

    // Scale reference line
    if (scalePoint1 != null) {
      final sp1 = Offset(scalePoint1!.x, scalePoint1!.y);
      canvas.drawRect(
        Rect.fromCenter(center: sp1, width: 12, height: 12),
        Paint()..color = Colors.orange..style = PaintingStyle.fill,
      );
      canvas.drawRect(
        Rect.fromCenter(center: sp1, width: 12, height: 12),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      _drawLabel(canvas, Offset(sp1.dx + 8, sp1.dy - 14),
          'P1', Colors.orange);
    }
    if (scalePoint2 != null) {
      final sp2 = Offset(scalePoint2!.x, scalePoint2!.y);
      canvas.drawRect(
        Rect.fromCenter(center: sp2, width: 12, height: 12),
        Paint()..color = Colors.orange..style = PaintingStyle.fill,
      );
      canvas.drawRect(
        Rect.fromCenter(center: sp2, width: 12, height: 12),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      _drawLabel(canvas, Offset(sp2.dx + 8, sp2.dy - 14),
          'P2', Colors.orange);
    }
    if (scalePoint1 != null && scalePoint2 != null) {
      final sp1 = Offset(scalePoint1!.x, scalePoint1!.y);
      final sp2 = Offset(scalePoint2!.x, scalePoint2!.y);
      canvas.drawLine(sp1, sp2,
          Paint()..color = Colors.orange..strokeWidth = 2.5);
      _drawEndTick(canvas, sp1, sp2,
          Paint()..color = Colors.orange..strokeWidth = 2);
      _drawEndTick(canvas, sp2, sp1,
          Paint()..color = Colors.orange..strokeWidth = 2);
      final midX = (sp1.dx + sp2.dx) / 2;
      final midY = (sp1.dy + sp2.dy) / 2;
      final pxLen = math.sqrt(math.pow(sp2.dx - sp1.dx, 2) +
          math.pow(sp2.dy - sp1.dy, 2));
      final labelText = scaleRealMm != null
          ? '${scaleRealMm!.toStringAsFixed(1)}mm (${pxLen.toStringAsFixed(0)}px)'
          : '${pxLen.toStringAsFixed(0)}px';
      _drawLabelWithBg(canvas, Offset(midX, midY - 14),
          labelText, Colors.orange);
    }

    // Femoral head circles
    void drawFemoralHead(Pt center) {
      canvas.drawCircle(
          Offset(center.x, center.y), commonRadius, circlePaint);
      _drawCross(canvas, Offset(center.x, center.y), centerPaint);
      if (phase == Phase.femoralRadius || phase == Phase.done) {
        canvas.drawCircle(
            Offset(center.x + commonRadius, center.y), 7, handlePaint);
        canvas.drawCircle(
            Offset(center.x + commonRadius, center.y),
            7,
            Paint()
              ..color = Colors.green
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5);
      }
    }

    if (leftCenter != null) drawFemoralHead(leftCenter!);
    if (rightCenter != null) drawFemoralHead(rightCenter!);

    // S1/L1 landmarks
    final spinePoints = <Pt?>[
      s1Anterior, s1Posterior, l1Anterior, l1Posterior
    ];
    final spineLabels = ['S1 ant', 'S1 post', 'L1 ant', 'L1 post'];
    for (int i = 0; i < spinePoints.length; i++) {
      final p = spinePoints[i];
      if (p == null) continue;
      canvas.drawCircle(Offset(p.x, p.y), 6, pointPaint);
      _drawLabel(canvas, Offset(p.x + 8, p.y - 10),
          spineLabels[i], Colors.yellow);
    }
    if (s1Anterior != null && s1Posterior != null) {
      canvas.drawLine(
        Offset(s1Anterior!.x, s1Anterior!.y),
        Offset(s1Posterior!.x, s1Posterior!.y),
        Paint()..color = Colors.cyan..strokeWidth = 2,
      );
    }
    if (l1Anterior != null && l1Posterior != null) {
      canvas.drawLine(
        Offset(l1Anterior!.x, l1Anterior!.y),
        Offset(l1Posterior!.x, l1Posterior!.y),
        Paint()..color = Colors.orange..strokeWidth = 2,
      );
    }

    // C7 landmarks
    final c7Paint = Paint()
      ..color = Colors.lime
      ..style = PaintingStyle.fill;
    if (c7Anterior != null) {
      canvas.drawCircle(
          Offset(c7Anterior!.x, c7Anterior!.y), 6, c7Paint);
      _drawLabel(canvas,
          Offset(c7Anterior!.x + 8, c7Anterior!.y - 10),
          'C7 ant', Colors.lime);
    }
    if (c7Posterior != null) {
      canvas.drawCircle(
          Offset(c7Posterior!.x, c7Posterior!.y), 6, c7Paint);
      _drawLabel(canvas,
          Offset(c7Posterior!.x + 8, c7Posterior!.y - 10),
          'C7 post', Colors.lime);
    }
    if (c7Anterior != null && c7Posterior != null) {
      canvas.drawLine(
        Offset(c7Anterior!.x, c7Anterior!.y),
        Offset(c7Posterior!.x, c7Posterior!.y),
        Paint()..color = Colors.lime..strokeWidth = 2,
      );
    }

    // Measurement results
    if (result != null) {
      canvas.drawCircle(
          Offset(result!.hipAxisCenter.x, result!.hipAxisCenter.y),
          5, Paint()..color = Colors.purple);
      canvas.drawCircle(
          Offset(result!.s1Midpoint.x, result!.s1Midpoint.y),
          5, Paint()..color = Colors.white);
      canvas.drawLine(
        Offset(result!.hipAxisCenter.x, result!.hipAxisCenter.y),
        Offset(result!.s1Midpoint.x, result!.s1Midpoint.y),
        Paint()..color = Colors.purple..strokeWidth = 2,
      );
      const lineLength = 180.0;
      canvas.drawLine(
        Offset(result!.s1Midpoint.x, result!.s1Midpoint.y),
        Offset(
          result!.s1Midpoint.x + result!.s1NormalDownUnit.x * lineLength,
          result!.s1Midpoint.y + result!.s1NormalDownUnit.y * lineLength,
        ),
        Paint()..color = Colors.white..strokeWidth = 2,
      );

      if (result!.c7Midpoint != null && s1Posterior != null) {
        final c7m = result!.c7Midpoint!;
        final s1p = s1Posterior!;
        canvas.drawLine(
          Offset(c7m.x, c7m.y),
          Offset(c7m.x, s1p.y),
          Paint()..color = Colors.lime..strokeWidth = 2.5,
        );
        _drawDashedLine(
          canvas,
          Offset(s1p.x, s1p.y),
          Offset(c7m.x, s1p.y),
          Paint()..color = Colors.lime..strokeWidth = 1.5,
        );
        final midX = (s1p.x + c7m.x) / 2;
        final svaLabel = result!.svaMm != null
            ? 'SVA: ${result!.svaMm!.toStringAsFixed(1)}mm'
            : 'SVA: ${result!.svaPx!.toStringAsFixed(1)}px';
        _drawLabelWithBg(canvas, Offset(midX, s1p.y + 16),
            svaLabel, Colors.lime);
      }
    }
  }

  void _drawEndTick(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len == 0) return;
    final perpX = -dy / len * 8;
    final perpY = dx / len * 8;
    canvas.drawLine(
      Offset(p1.dx + perpX, p1.dy + perpY),
      Offset(p1.dx - perpX, p1.dy - perpY),
      paint,
    );
  }

  void _drawDashedLine(
      Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const dashLength = 8.0;
    const gapLength = 4.0;
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist == 0) return;
    final unitX = dx / dist;
    final unitY = dy / dist;
    double traveled = 0;
    bool drawing = true;
    while (traveled < dist) {
      final segLen = drawing ? dashLength : gapLength;
      final end = math.min(traveled + segLen, dist);
      if (drawing) {
        canvas.drawLine(
          Offset(p1.dx + unitX * traveled, p1.dy + unitY * traveled),
          Offset(p1.dx + unitX * end, p1.dy + unitY * end),
          paint,
        );
      }
      traveled = end;
      drawing = !drawing;
    }
  }

  void _drawLabel(Canvas canvas, Offset position,
      String text, Color color) {
    final tp = TextPainter(
      text: TextSpan(
          text: text, style: TextStyle(color: color, fontSize: 12)),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    tp.paint(canvas, position);
  }

  void _drawLabelWithBg(Canvas canvas, Offset position,
      String text, Color textColor) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
              color: textColor,
              fontSize: 12,
              fontWeight: FontWeight.bold)),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(position.dx - 3, position.dy - 2,
            tp.width + 6, tp.height + 4),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xB2000000),
    );
    tp.paint(canvas, position);
  }

  void _drawCross(Canvas canvas, Offset c, Paint paint) {
    canvas.drawLine(
        Offset(c.dx - 8, c.dy), Offset(c.dx + 8, c.dy), paint);
    canvas.drawLine(
        Offset(c.dx, c.dy - 8), Offset(c.dx, c.dy + 8), paint);
  }

  @override
  bool shouldRepaint(covariant SpinopelvicPainter oldDelegate) => true;
}

// ── ZoomRefineDialog ──────────────────────────────────
class ZoomRefineDialog extends StatefulWidget {
  final ui.Image image;
  final Pt initialPoint;
  final String title;

  const ZoomRefineDialog({
    super.key,
    required this.image,
    required this.initialPoint,
    required this.title,
  });

  @override
  State<ZoomRefineDialog> createState() => _ZoomRefineDialogState();
}

class _ZoomRefineDialogState extends State<ZoomRefineDialog> {
  late Pt selectedPoint;
  static const double cropHalf = 80.0;
  static const double zoomScale = 4.0;
  late Rect _srcRect;
  final GlobalKey _paintKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    selectedPoint = widget.initialPoint.copy();
    final w = widget.image.width.toDouble();
    final h = widget.image.height.toDouble();
    final left = math.max(0.0, widget.initialPoint.x - cropHalf);
    final top = math.max(0.0, widget.initialPoint.y - cropHalf);
    final right = math.min(w, widget.initialPoint.x + cropHalf);
    final bottom = math.min(h, widget.initialPoint.y + cropHalf);
    _srcRect = Rect.fromLTRB(left, top, right, bottom);
  }

  void _updateFromLocal(Offset localPosition) {
    final renderObject =
        _paintKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderObject == null) return;
    final size = renderObject.size;
    if (size.width <= 0 || size.height <= 0) return;
    final clampedDx = localPosition.dx.clamp(0.0, size.width);
    final clampedDy = localPosition.dy.clamp(0.0, size.height);
    final imgX =
        _srcRect.left + (clampedDx / size.width) * _srcRect.width;
    final imgY =
        _srcRect.top + (clampedDy / size.height) * _srcRect.height;
    setState(() {
      selectedPoint = Pt(
        imgX.clamp(0.0, widget.image.width.toDouble() - 1),
        imgY.clamp(0.0, widget.image.height.toDouble() - 1),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final dstW = _srcRect.width * zoomScale;
    final dstH = _srcRect.height * zoomScale;
    return AlertDialog(
      title: Text('Refine: ${widget.title}'),
      content: SizedBox(
        width: dstW,
        height: dstH,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateFromLocal(d.localPosition),
          onPanStart: (d) => _updateFromLocal(d.localPosition),
          onPanUpdate: (d) => _updateFromLocal(d.localPosition),
          child: RepaintBoundary(
            key: _paintKey,
            child: CustomPaint(
              size: Size(dstW, dstH),
              painter: ZoomCropPainter(
                image: widget.image,
                srcRect: _srcRect,
                selectedPoint: selectedPoint,
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.pop(context, widget.initialPoint),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, selectedPoint),
          child: const Text('OK'),
        ),
      ],
    );
  }
}

class ZoomCropPainter extends CustomPainter {
  final ui.Image image;
  final Rect srcRect;
  final Pt selectedPoint;

  ZoomCropPainter({
    required this.image,
    required this.srcRect,
    required this.selectedPoint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(image, srcRect,
        Rect.fromLTWH(0, 0, size.width, size.height), Paint());
    final centerPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5;
    canvas.drawLine(
        Offset(size.width / 2 - 12, size.height / 2),
        Offset(size.width / 2 + 12, size.height / 2),
        centerPaint);
    canvas.drawLine(
        Offset(size.width / 2, size.height / 2 - 12),
        Offset(size.width / 2, size.height / 2 + 12),
        centerPaint);
    final px =
        ((selectedPoint.x - srcRect.left) / srcRect.width) * size.width;
    final py =
        ((selectedPoint.y - srcRect.top) / srcRect.height) * size.height;
    final p = Paint()
      ..color = Colors.red
      ..strokeWidth = 2;
    canvas.drawLine(Offset(px - 10, py), Offset(px + 10, py), p);
    canvas.drawLine(Offset(px, py - 10), Offset(px, py + 10), p);
    canvas.drawCircle(Offset(px, py), 4,
        Paint()
          ..color = Colors.red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant ZoomCropPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.srcRect != srcRect ||
      oldDelegate.selectedPoint.x != selectedPoint.x ||
      oldDelegate.selectedPoint.y != selectedPoint.y;
}