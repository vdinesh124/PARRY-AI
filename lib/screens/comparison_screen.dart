import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';

const bg = Color(0xFFF8FAFC);
const panel = Color(0xFFFFFFFF);
const purple = Color(0xFF2563EB);
const cyan = Color(0xFF0EA5E9);
const muted = Color(0xFF64748B);
const ink = Color(0xFF0F172A);
const inkBody = Color(0xFF334155);
const borderCol = Color(0xFFE2E8F0);

class ComparisonScreen extends StatefulWidget {
  final String prompt;
  final List<dynamic> models;
  final List<dynamic> results;
  final String finalAnswer;
  final Map<String, dynamic>? comparison;
  final String? jobId;

  const ComparisonScreen({
    super.key,
    required this.prompt,
    required this.models,
    this.results = const [],
    this.finalAnswer = '',
    this.comparison,
    this.jobId,
  });

  @override
  State<ComparisonScreen> createState() => _ComparisonScreenState();
}

class _ComparisonScreenState extends State<ComparisonScreen> {
  List<dynamic> results = [];
  Map<String, dynamic> comparison = {};
  String finalAnswer = '';

  bool loading = false;
  bool completed = false;
  String? pollError;
  bool polling = false;

  @override
  void initState() {
    super.initState();

    results = List<dynamic>.from(widget.results);
    comparison = Map<String, dynamic>.from(widget.comparison ?? {});
    finalAnswer = widget.finalAnswer;

    completed = widget.jobId == null;

    if (widget.jobId != null) {
      loading = true;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pollJob();
      });
    }
  }

  Future<void> _pollJob() async {
    if (polling || completed || widget.jobId == null) return;

    polling = true;
    int errors = 0;

    while (mounted && !completed) {
      try {
        final data = await ApiService.getChatJobStatus(widget.jobId!);

        if (!mounted) break;

        setState(() {
          if (data['results'] is List) {
            results = List<dynamic>.from(data['results']);
          }

          if (data['comparison'] is Map) {
            comparison = Map<String, dynamic>.from(data['comparison']);
          }

          final first = data['firstAnswer'];

          if (finalAnswer.isEmpty &&
              first is Map &&
              first['answer'] != null) {
            finalAnswer = first['answer'].toString();
          }

          if (data['finalAnswer'] != null &&
              data['finalAnswer'].toString().isNotEmpty) {
            finalAnswer = data['finalAnswer'].toString();
          }

          if (data['completed'] == true) {
            completed = true;
            loading = false;
          }

          pollError = null;
        });

        errors = 0;
      } catch (e) {
        errors++;

        if (!mounted) break;

        setState(() {
          pollError = e.toString();
        });

        if (errors >= 8) {
          setState(() {
            loading = false;
          });
          break;
        }
      }

      if (!completed && mounted) {
        await Future.delayed(
          Duration(milliseconds: errors == 0 ? 700 : 1200),
        );
      }
    }

    polling = false;
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String && value.trim().isNotEmpty) {
      return double.tryParse(value.trim());
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final score = _toDouble(comparison['agreementScore']);

    final quality = comparison['qualityAnalysis'] is List
        ? comparison['qualityAnalysis'] as List
        : [];

    final common = comparison['commonPoints'] is List
        ? comparison['commonPoints'] as List
        : [];

    final differences = comparison['differences'] is List
        ? comparison['differences'] as List
        : [];

    final successful = results.where(
      (item) => item is Map && item['success'] == true,
    ).length;

    final width = MediaQuery.of(context).size.width;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: panel,
        foregroundColor: ink,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: borderCol),
        ),
        title: const Text(
          'PARRY AI  •  COMPARISON',
          style: TextStyle(
            color: ink,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            fontSize: 15,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'INTELLIGENCE REPORT',
                  style: TextStyle(
                    color: purple,
                    letterSpacing: 3,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'AI Comparison',
                  style: TextStyle(
                    color: ink,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 20),

                if (loading)
                  _card(
                    child: Row(
                      children: [
                        const SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: cyan,
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Text(
                            'Collecting responses: ${results.length}/${widget.models.length}',
                            style: const TextStyle(color: cyan),
                          ),
                        ),
                      ],
                    ),
                  ),

                if (pollError != null)
                  _card(
                    child: Text(
                      'Connection issue: $pollError',
                      style: const TextStyle(color: Color(0xFFD97706)),
                    ),
                  ),

                const SizedBox(height: 18),

                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _heading('Your Prompt', Icons.chat_bubble_outline),
                      const SizedBox(height: 14),
                      SelectableText(
                        widget.prompt,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 16,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                Wrap(
                  spacing: 15,
                  runSpacing: 15,
                  children: [
                    SizedBox(
                      width: width > 650 ? 300 : width - 40,
                      child: _card(
                        child: Column(
                          children: [
                            const Text(
                              'MODEL AGREEMENT',
                              style: TextStyle(
                                color: muted,
                                letterSpacing: 2,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(height: 18),
                              SizedBox(
                                width: 120,
                                height: 120,
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween<double>(
                                    begin: 0,
                                    end: score == null
                                        ? 0
                                        : (score / 100).clamp(0.0, 1.0),
                                  ),
                                  duration: const Duration(milliseconds: 520),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, animatedVal, _) {
                                    return Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        CircularProgressIndicator(
                                          value: animatedVal,
                                          strokeWidth: 9,
                                          backgroundColor:
                                              const Color(0xFFE2E8F0),
                                          valueColor:
                                              const AlwaysStoppedAnimation(
                                            purple,
                                          ),
                                        ),
                                        Text(
                                          score == null
                                              ? '--'
                                              : '${(animatedVal * 100).round()}%',
                                          style: const TextStyle(
                                            color: ink,
                                            fontSize: 30,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            const SizedBox(height: 12),
                            const Text(
                              'Agreement estimate',
                              style: TextStyle(color: muted),
                            ),
                          ],
                        ),
                      ),
                    ),

                    SizedBox(
                      width: width > 650 ? 300 : width - 40,
                      child: _card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _heading(
                              'Best Response',
                              Icons.workspace_premium,
                            ),
                            const SizedBox(height: 18),
                            Text(
                              comparison['bestModel']?.toString() ??
                                  'Waiting for comparison...',
                              style: const TextStyle(
                                fontSize: 19,
                                color: purple,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              comparison['bestModelReason']?.toString() ??
                                  'The comparison engine is working.',
                              style: const TextStyle(
                                color: muted,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    SizedBox(
                      width: width > 650 ? 300 : width - 40,
                      child: _card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _heading('Models Analyzed', Icons.hub_outlined),
                            const SizedBox(height: 15),
                            Text(
                              '$successful',
                              style: const TextStyle(
                                fontSize: 40,
                                color: cyan,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Text(
                              'Successful responses',
                              style: TextStyle(color: muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 25),

                if (comparison['agreement'] != null) ...[
                  _sectionTitle('Model Agreement'),
                  const SizedBox(height: 12),
                  _card(
                    child: Text(
                      comparison['agreement'].toString(),
                      style: const TextStyle(
                        color: inkBody,
                        height: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 25),
                ],

                _sectionTitle('Individual AI Responses'),
                const SizedBox(height: 12),

                if (results.isEmpty)
                  _empty('Waiting for the first AI response...'),

                ...results.map((item) {
                  if (item is! Map) {
                    return const SizedBox.shrink();
                  }

                  final success = item['success'] == true;
                  final model = item['model']?.toString() ?? 'AI Model';

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.smart_toy_outlined,
                                color: cyan,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  model,
                                  style: const TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Icon(
                                success
                                    ? Icons.check_circle
                                    : Icons.error_outline,
                                color: success
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFD97706),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SelectableText(
                            success
                                ? (item['answer'] ?? item['response'] ?? '')
                                    .toString()
                                : (item['error'] ?? 'Model request failed.')
                                    .toString(),
                            style: const TextStyle(
                              color: inkBody,
                              height: 1.6,
                            ),
                          ),
                          if (_toDouble(item['duration']) != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Response time: ${(_toDouble(item['duration'])! / 1000).toStringAsFixed(2)} seconds',
                              style: const TextStyle(
                                color: muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),

                const SizedBox(height: 25),
                _sectionTitle('Response Quality Analysis'),
                const SizedBox(height: 12),

                if (quality.isEmpty)
                  _empty(
                    loading
                        ? 'Quality analysis will appear after comparison.'
                        : successful < 2
                            ? 'At least two successful model responses are required.'
                            : 'Quality analysis unavailable. Check the backend comparison logs.',
                  ),

                ...quality.map((item) {
                  if (item is! Map) {
                    return const SizedBox.shrink();
                  }

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['model']?.toString() ?? 'AI Model',
                            style: const TextStyle(
                              color: ink,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 15),
                          _metric('Relevance', item['relevance']),
                          _metric('Completeness', item['completeness']),
                          _metric('Clarity', item['clarity']),
                          const SizedBox(height: 8),
                          Text(
                            item['reason']?.toString() ?? '',
                            style: const TextStyle(
                              color: muted,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),

                const SizedBox(height: 25),
                _sectionTitle('Common Points'),
                const SizedBox(height: 12),
                _bulletPanel(common, cyan, Icons.check_circle_outline),

                const SizedBox(height: 25),
                _sectionTitle('Key Differences'),
                const SizedBox(height: 12),
                _bulletPanel(differences, purple, Icons.compare_arrows),

                const SizedBox(height: 25),

                _card(
                  color: const Color(0xFFEFF6FF),
                  borderColor: const Color(0xFFBFDBFE),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.auto_awesome, color: purple),
                          SizedBox(width: 10),
                          Text(
                            'PARRY AI FINAL ANSWER',
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      SelectableText(
                        finalAnswer.isEmpty
                            ? 'Waiting for an AI response...'
                            : finalAnswer,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 15,
                          height: 1.7,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: finalAnswer.isEmpty
                              ? null
                              : () {
                                  Clipboard.setData(
                                    ClipboardData(text: finalAnswer),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Final answer copied.'),
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.copy),
                          label: const Text('Copy Answer'),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 30),
                Center(
                  child: Text(
                    completed
                        ? 'COMPARISON COMPLETED'
                        : 'PARRY AI IS WORKING',
                    style: const TextStyle(
                      color: muted,
                      letterSpacing: 2,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card({
    required Widget child,
    Color color = panel,
    Color borderColor = borderCol,
  }) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, inner) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 8),
            child: inner,
          ),
        );
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: double.infinity,
        padding: const EdgeInsets.all(19),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A0F172A),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: child,
      ),
    );
  }

  Widget _empty(String message) {
    return _card(
      child: Text(
        message,
        style: const TextStyle(color: muted, height: 1.5),
      ),
    );
  }

  Widget _heading(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: purple),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            color: ink,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        color: ink,
        fontSize: 21,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Widget _metric(String title, dynamic value) {
    final score = _toDouble(value);

    final validScore = score != null &&
        score.isFinite &&
        score >= 0 &&
        score <= 10;

    final safeScore = validScore ? score!.clamp(0.0, 10.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(color: muted)),
              Text(
                validScore
                    ? '${safeScore.toStringAsFixed(1)}/10'
                    : '--/10',
                style: const TextStyle(
                  color: cyan,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(
              begin: 0,
              end: validScore ? safeScore / 10 : 0,
            ),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, val, _) {
              return LinearProgressIndicator(
                value: val,
                minHeight: 7,
                backgroundColor: const Color(0xFFE2E8F0),
                valueColor: AlwaysStoppedAnimation(
                  validScore ? purple : const Color(0xFFCBD5E1),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _bulletPanel(List items, Color color, IconData icon) {
    return _card(
      child: items.isEmpty
          ? const Text(
              'Analysis will appear after comparison.',
              style: TextStyle(color: muted),
            )
          : Column(
              children: items.map((item) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, color: color, size: 19),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          item.toString(),
                          style: const TextStyle(
                            color: inkBody,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }
}