
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'services/api_service.dart';
import 'screens/comparison_screen.dart';

void main() => runApp(const ParryAI());

const Color bg = Color(0xFFF8FAFC);
const Color panel = Color(0xFFFFFFFF);
const Color purple = Color(0xFF2563EB);
const Color cyan = Color(0xFF0EA5E9);
const Color ink = Color(0xFF0F172A);
const Color inkBody = Color(0xFF334155);
const Color muted = Color(0xFF64748B);
const Color borderCol = Color(0xFFE2E8F0);

Color op(Color c, double opacity) => c.withValues(alpha: opacity);

class ParryAI extends StatelessWidget {
  const ParryAI({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'PARRY AI',
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: purple,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        textTheme: ThemeData.light().textTheme.apply(
          bodyColor: ink,
          displayColor: ink,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF1F5F9),
          hintStyle: const TextStyle(color: muted),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: borderCol),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: borderCol),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: purple, width: 1.5),
          ),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final scaffoldKey = GlobalKey<ScaffoldState>();
  final promptController = TextEditingController();
  final canvasController = TextEditingController();
  final canvasInstructionController = TextEditingController();
  final webQueryController = TextEditingController();
  final modelSearchController = TextEditingController();

  late AnimationController backgroundController;

  int currentPage = 0;
  bool loading = false;
  bool modelsLoading = false;
  bool backendTesting = false;
  bool cursorVisible = false;
  bool webSearchLoading = false;
  bool canvasBusy = false;

  String canvasMode = 'Document';
  String webSearchError = '';
  String webSearchMessage = '';
  String? modelError;

  String backendStatus = 'Not tested';
  String modelSearch = '';
  String providerFilter = 'All';
  String finalAnswer = '';

  Offset cursorPosition = const Offset(-300, -300);

  List<dynamic> allModels = [];
  List<String> selectedModels = [];
  List<dynamic> outputResults = [];
  List<dynamic> webSearchSources = [];

  final List<String> traceLogs = [];

  final List<String> pages = [
    'AI Chat',
    'Canvas',
    'Execution Trace',
    'Final Output',
    'Web Search',
    'Backend',
  ];

  final List<IconData> pageIcons = [
    Icons.chat_bubble_outline,
    Icons.dashboard_customize_outlined,
    Icons.route_outlined,
    Icons.output_rounded,
    Icons.travel_explore,
    Icons.cloud_outlined,
  ];

  // Provider names are taken directly from the backend catalogue.
  List<String> get providers {
    final detected = allModels
        .map((model) => getProvider(model))
        .where((provider) => provider.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    return ['All', ...detected];
  }

  @override
  void initState() {
    super.initState();

    backgroundController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();

    addTrace('PARRY AI initialized.');
    loadModels();
  }

  @override
  void dispose() {
    backgroundController.dispose();
    promptController.dispose();
    canvasController.dispose();
    canvasInstructionController.dispose();
    webQueryController.dispose();
    modelSearchController.dispose();
    super.dispose();
  }

  // LOGGING

  void addTrace(String message) {
    if (!mounted) return;

    setState(() {
      traceLogs.add(
        '[${DateTime.now().toString().substring(11, 19)}] $message',
      );

      if (traceLogs.length > 150) {
        traceLogs.removeAt(0);
      }
    });
  }

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white)),
        backgroundColor: ink,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> copyText(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    showMessage('Copied to clipboard.');
  }

  // MODEL MANAGEMENT

  Future<void> loadModels() async {
    if (modelsLoading) return;

    setState(() {
      modelsLoading = true;
      modelError = null;
    });

    addTrace('Loading AI models...');

    try {
      final models = await ApiService.fetchModels()
          .timeout(const Duration(seconds: 25));

      if (!mounted) return;

      setState(() {
        allModels = List<dynamic>.from(models);

        if (allModels.isEmpty) {
          modelError = 'No models were returned by the backend.';
        }

        // Keep only selections that still exist in the refreshed catalogue.
        final availableIds = allModels.map(modelId).toSet();
        selectedModels.removeWhere(
          (id) => !availableIds.contains(id),
        );
      });

      addTrace('Loaded ${allModels.length} AI models.');
    } catch (e) {
      if (!mounted) return;

      setState(() => modelError = e.toString());
      addTrace('Model loading failed: $e');
    } finally {
      if (mounted) setState(() => modelsLoading = false);
    }
  }

  String modelName(dynamic model) {
    if (model is Map) {
      return (model['name'] ?? model['id'] ?? 'Unknown').toString();
    }
    return model.toString();
  }

  String modelId(dynamic model) {
    if (model is Map) {
      return (model['id'] ?? model['name'] ?? '').toString();
    }
    return model.toString();
  }

  String getProvider(dynamic model) {
    // Prefer the exact provider name supplied by the backend.
    if (model is Map && model['provider'] != null) {
      final provider = model['provider'].toString().trim();
      if (provider.isNotEmpty) return provider;
    }

    // Fallback for older backend responses without a provider field.
    final value = '${modelName(model)} ${modelId(model)}'.toLowerCase();

    if (value.contains('gemini')) return 'Gemini';
    if (value.contains('deepseek')) return 'DeepSeek';
    if (value.contains('claude')) return 'Claude';
    if (value.contains('grok')) return 'Grok';
    if (value.contains('nvidia')) return 'NVIDIA';
    if (value.contains('liquid')) return 'Liquid AI';
    if (value.contains('recursive')) return 'Recursive';
    if (value.contains('scaledown')) return 'ScaleDown';
    if (value.contains('z.ai') || value.contains('z-ai')) return 'Z.AI';
    if (value.contains('gemma') || value.contains('google')) {
      return 'Google';
    }
    if (value.contains('groq')) return 'Groq';

    return 'Other';
  }

  List<dynamic> get visibleModels {
    return allModels.where((model) {
      final providerMatch =
          providerFilter == 'All' || getProvider(model) == providerFilter;

      final query = modelSearch.toLowerCase();

      final searchMatch =
          modelName(model).toLowerCase().contains(query) ||
          modelId(model).toLowerCase().contains(query) ||
          getProvider(model).toLowerCase().contains(query);

      return providerMatch && searchMatch;
    }).toList();
  }

  void toggleModel(dynamic model) {
    final id = modelId(model);
    if (id.isEmpty) return;

    setState(() {
      if (selectedModels.contains(id)) {
        selectedModels.remove(id);
      } else {
        // No artificial 8-model limit.
        selectedModels.add(id);
      }
    });

    addTrace(
      selectedModels.contains(id)
          ? 'Selected model: ${modelName(model)}'
          : 'Deselected model: ${modelName(model)}',
    );
  }

  void selectAllVisible() {
    setState(() {
      for (final model in visibleModels) {
        final id = modelId(model);

        if (id.isNotEmpty && !selectedModels.contains(id)) {
          selectedModels.add(id);
        }
      }
    });

    showMessage('${selectedModels.length} models selected.');
  }

  void clearModels() {
    setState(() => selectedModels.clear());
    showMessage('Model selection cleared.');
  }

  // SHARED AI JOB

  Future<Map<String, dynamic>> startComparison(String prompt) async {
    final modelIds = List<String>.from(selectedModels);

    final result = await ApiService.startChatJob(prompt, modelIds);
    final jobId = result['jobId']?.toString();

    if (jobId == null || jobId.isEmpty) {
      throw Exception('Backend did not return a job ID.');
    }

    if (!mounted) throw Exception('Screen closed.');

    await Navigator.push<dynamic>(
      context,
      PageRouteBuilder<dynamic>(
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 190),
        pageBuilder: (_, _, _) => ComparisonScreen(
          prompt: prompt,
          models: modelIds,
          jobId: jobId,
        ),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );

    if (!mounted) throw Exception('Screen closed.');

    return ApiService.getChatJobStatus(jobId);
  }

  String extractAnswer(Map<String, dynamic> data) {
    final first = data['firstAnswer'];
    String answer = data['finalAnswer']?.toString() ?? '';

    if (answer.isEmpty && first is Map && first['answer'] != null) {
      answer = first['answer'].toString();
    }

    return answer;
  }

  void saveResults(Map<String, dynamic> data, String answer) {
    setState(() {
      outputResults = data['results'] is List
          ? List<dynamic>.from(data['results'])
          : [];
      finalAnswer = answer;
    });
  }

  // AI COMPARISON

  Future<void> runParryAI() async {
    final prompt = promptController.text.trim();

    if (prompt.isEmpty) {
      showMessage('Enter a prompt first.');
      return;
    }

    if (selectedModels.isEmpty) {
      showMessage('Select at least one AI model.');
      return;
    }

    setState(() => loading = true);
    addTrace(
      'Starting PARRY AI comparison with ${selectedModels.length} models...',
    );

    try {
      final data = await startComparison(prompt);

      if (!mounted) return;

      final answer = extractAnswer(data);
      saveResults(data, answer);

      addTrace('Comparison results received.');
    } catch (e) {
      addTrace('Comparison error: $e');
      showMessage('Unable to complete comparison: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  // CANVAS AI

  Future<void> runCanvasAI(String action) async {
    final content = canvasController.text.trim();
    final instruction = canvasInstructionController.text.trim();

    if (action == 'Write' && instruction.isEmpty) {
      showMessage('Enter an instruction first.');
      return;
    }

    if (action != 'Write' && content.isEmpty) {
      showMessage('Enter some content in Canvas first.');
      return;
    }

    if (selectedModels.isEmpty) {
      showMessage('Select AI models on the AI Chat page first.');
      return;
    }

    String task;

    switch (action) {
      case 'Improve':
        task = 'Improve the content while preserving its meaning.';
        break;
      case 'Explain':
        task = 'Explain the content clearly and simply.';
        break;
      case 'Summarize':
        task = 'Summarize the content and retain important points.';
        break;
      case 'Continue':
        task = 'Continue the content naturally from where it ends.';
        break;
      default:
        task = instruction;
    }

    final prompt = '''
You are PARRY AI Canvas Assistant.

Mode: $canvasMode
Action: $action

Task:
$task

Additional instructions:
$instruction

Content:
$content

Return a clean, useful result.
${canvasMode == 'Code' ? 'For code, preserve correct syntax and formatting.' : ''}
''';

    setState(() => canvasBusy = true);
    addTrace('Canvas AI started: $action ($canvasMode).');

    try {
      final data = await startComparison(prompt);

      if (!mounted) return;

      final answer = extractAnswer(data);

      if (answer.trim().isEmpty) {
        throw Exception('PARRY AI returned an empty response.');
      }

      setState(() {
        canvasController.text = action == 'Continue'
            ? '$content\n\n$answer'
            : answer;

        canvasInstructionController.clear();

        outputResults = data['results'] is List
            ? List<dynamic>.from(data['results'])
            : [];

        finalAnswer = answer;
      });

      addTrace('Canvas AI completed: $action.');
      showMessage('Canvas updated successfully.');
    } catch (e) {
      addTrace('Canvas AI failed: $e');
      showMessage('Canvas error: $e');
    } finally {
      if (mounted) setState(() => canvasBusy = false);
    }
  }

  // WEB SEARCH

  Future<void> performWebSearch() async {
    final query = webQueryController.text.trim();

    if (query.isEmpty) {
      showMessage('Enter something to search.');
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      webSearchLoading = true;
      webSearchError = '';
      webSearchMessage = '';
      webSearchSources = [];
    });

    addTrace('Searching the web: $query');

    try {
      final data = await ApiService.searchWeb(query);

      if (!mounted) return;

      setState(() {
        webSearchSources = data['sources'] is List
            ? List<dynamic>.from(data['sources'])
            : [];

        webSearchMessage =
            (data['message'] ?? 'Search completed.').toString();
      });

      addTrace(
        'Web search completed. ${webSearchSources.length} sources found.',
      );

      if (webSearchSources.isEmpty) {
        showMessage('Search completed, but no sources were found.');
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        webSearchError = e.toString().replaceFirst('Exception: ', '');
      });

      addTrace('Web search failed: $e');
    } finally {
      if (mounted) setState(() => webSearchLoading = false);
    }
  }

  Future<void> openSource(String value) async {
    final uri = Uri.tryParse(value);

    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      showMessage('This source has an invalid URL.');
      return;
    }

    try {
      final opened = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!opened) showMessage('Could not open this source.');
    } catch (e) {
      showMessage('Unable to open link: $e');
    }
  }

  // BACKEND

  Future<void> testBackend() async {
    setState(() => backendTesting = true);

    try {
      final result = await ApiService.testBackend()
          .timeout(const Duration(seconds: 20));

      if (!mounted) return;

      setState(() => backendStatus = result.toString());
      addTrace('Backend connection tested.');
    } catch (e) {
      if (!mounted) return;

      setState(() => backendStatus = 'Connection failed: $e');
      addTrace('Backend connection failed.');
    } finally {
      if (mounted) setState(() => backendTesting = false);
    }
  }

  // NAVIGATION

  void openPage(int index) {
    setState(() => currentPage = index);
  }

  // MAIN BUILD

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 950;

    return Scaffold(
      key: scaffoldKey,
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: panel,
              child: SafeArea(child: buildSidebar(true)),
            ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(color: bg),
          ),
          SafeArea(
            child: Row(
              children: [
                if (wide) buildSidebar(),
                Expanded(
                  child: Column(
                    children: [
                      buildTopBar(!wide),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) {
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.016),
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey(currentPage),
                            child: buildCurrentPage(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // SIDEBAR

  Widget buildSidebar([bool closeDrawer = false]) {
    return Container(
      width: 240,
      decoration: const BoxDecoration(
        color: panel,
        border: Border(
          right: BorderSide(color: borderCol),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 26),
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: purple,
              boxShadow: [
                BoxShadow(
                  color: op(purple, 0.22),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.auto_awesome,
              size: 28,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'PARRY AI',
            style: TextStyle(
              color: ink,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'MULTI-MODEL WORKSPACE',
            style: TextStyle(
              fontSize: 10,
              color: muted,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 28),
          Expanded(
            child: ListView.builder(
              itemCount: pages.length,
              itemBuilder: (context, index) {
                final active = currentPage == index;

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 3,
                  ),
                  child: HoverCard(
                    radius: 11,
                    active: active,
                    onTap: () {
                      openPage(index);
                      if (closeDrawer) Navigator.of(context).pop();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            pageIcons[index],
                            size: 19,
                            color: active ? purple : muted,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              pages[index],
                              style: TextStyle(
                                color: active ? purple : inkBody,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (active)
                            const Icon(
                              Icons.arrow_forward_ios,
                              size: 12,
                              color: purple,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            margin: const EdgeInsets.all(14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: borderCol),
            ),
            child: const Row(
              children: [
                Icon(Icons.circle, color: Color(0xFF059669), size: 9),
                SizedBox(width: 9),
                Text(
                  'PARRY AI  •  v2.0',
                  style: TextStyle(
                    color: muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // TOP BAR

  Widget buildTopBar(bool showMenu) {
    final ready = !modelsLoading && modelError == null && allModels.isNotEmpty;

    final status = modelsLoading
        ? 'Loading models'
        : ready
            ? 'System operational'
            : 'Check connection';

    final color = modelsLoading
        ? const Color(0xFFD97706)
        : ready
            ? const Color(0xFF059669)
            : const Color(0xFFDC2626);

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        color: panel,
        border: Border(
          bottom: BorderSide(color: borderCol),
        ),
      ),
      child: Row(
        children: [
          if (showMenu)
            IconButton(
              onPressed: () => scaffoldKey.currentState?.openDrawer(),
              icon: const Icon(Icons.menu, color: ink),
            ),
          Expanded(
            child: Text(
              pages[currentPage],
              style: const TextStyle(
                color: ink,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: op(color, 0.09),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: op(color, 0.28)),
            ),
            child: Row(
              children: [
                Icon(Icons.circle, size: 8, color: color),
                const SizedBox(width: 8),
                Text(
                  status,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Refresh model catalogue',
            onPressed: modelsLoading ? null : loadModels,
            icon: const Icon(Icons.refresh, color: inkBody),
          ),
        ],
      ),
    );
  }

  // PAGE ROUTER

  Widget buildCurrentPage() {
    switch (currentPage) {
      case 1:
        return buildCanvasPage();
      case 2:
        return buildTracePage();
      case 3:
        return buildOutputPage();
      case 4:
        return buildWebSearchPage();
      case 5:
        return buildBackendPage();
      default:
        return buildChatPage();
    }
  }

  // DASHBOARD

  Widget buildChatPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(25),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1150),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              const Text(
                'Intelligence, amplified.',
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 9),
              const Text(
                'One question. Multiple AI minds. One refined answer.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 25),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount:
                    MediaQuery.of(context).size.width > 700 ? 3 : 1,
                crossAxisSpacing: 13,
                mainAxisSpacing: 13,
                childAspectRatio: 3.1,
                children: [
                  statCard(
                    'AVAILABLE MODELS',
                    '${allModels.length}',
                    Icons.hub_outlined,
                    cyan,
                  ),
                  statCard(
                    'SELECTED MODELS',
                    '${selectedModels.length}',
                    Icons.check_circle_outline,
                    purple,
                  ),
                  statCard(
                    'COLLECTED RESPONSES',
                    '${outputResults.where((r) => r is Map && r['success'] == true).length}',
                    Icons.analytics_outlined,
                    const Color(0xFF059669),
                  ),
                ],
              ),
              const SizedBox(height: 25),
              buildPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.auto_awesome, color: cyan),
                        SizedBox(width: 10),
                        Text(
                          'YOUR PROMPT',
                          style: TextStyle(
                            color: cyan,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 17),
                    TextField(
                      controller: promptController,
                      minLines: 4,
                      maxLines: 8,
                      decoration: const InputDecoration(
                        hintText: 'Ask PARRY AI anything...',
                        border: InputBorder.none,
                        filled: false,
                      ),
                    ),
                    const Divider(color: borderCol),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        Text(
                          '${selectedModels.length} models selected',
                          style: const TextStyle(color: muted),
                        ),
                        Wrap(
                          spacing: 9,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => promptController.clear(),
                              icon: const Icon(Icons.delete_outline),
                              label: const Text('Clear'),
                            ),
                            ElevatedButton.icon(
                              onPressed: loading ? null : runParryAI,
                              icon: loading
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.bolt),
                              label: Text(
                                loading ? 'Starting...' : 'Compare AIs',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: purple,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'AI MODEL CONTROL CENTRE',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: selectAllVisible,
                    child: const Text('Select visible'),
                  ),
                  TextButton(
                    onPressed: clearModels,
                    child: const Text('Clear all'),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              TextField(
                controller: modelSearchController,
                onChanged: (value) => setState(() => modelSearch = value),
                decoration: const InputDecoration(
                  hintText: 'Search AI models...',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 13),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: providers.map((provider) {
                  return ChoiceChip(
                    label: Text(provider),
                    selected: providerFilter == provider,
                    onSelected: (_) =>
                        setState(() => providerFilter = provider),
                    selectedColor: op(purple, 0.5),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              buildModelArea(),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }

  Widget statCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return HoverCard(
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(
          children: [
            Icon(icon, color: color, size: 27),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: muted,
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    value,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 21,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // MODEL GRID

  Widget buildModelArea() {
    if (modelsLoading && allModels.isEmpty) {
      return buildPanel(
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    if (modelError != null && allModels.isEmpty) {
      return buildPanel(
        child: Column(
          children: [
            const Icon(Icons.error_outline, color: const Color(0xFFDC2626), size: 35),
            const SizedBox(height: 12),
            const Text('Could not load AI models'),
            const SizedBox(height: 10),
            SelectableText(modelError!),
            const SizedBox(height: 15),
            ElevatedButton.icon(
              onPressed: loadModels,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final models = visibleModels;

    if (models.isEmpty) {
      return buildPanel(
        child: const Center(child: Text('No models found.')),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 850
            ? 3
            : constraints.maxWidth > 550
                ? 2
                : 1;

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: 92,
            crossAxisSpacing: 13,
            mainAxisSpacing: 13,
          ),
          itemCount: models.length,
          itemBuilder: (context, index) {
            final model = models[index];
            final id = modelId(model);
            final selected = selectedModels.contains(id);

            return HoverCard(
              active: selected,
              onTap: () => toggleModel(model),
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Row(
                  children: [
                    Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: selected ? cyan : Colors.white38,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            modelName(model),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            getProvider(model),
                            style: const TextStyle(
                              color: muted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selected)
                      const Icon(Icons.bolt, color: cyan, size: 17),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // CREATIVE CANVAS

  Widget buildCanvasPage() {
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Creative Canvas',
            style: TextStyle(fontSize: 29, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 7),
          const Text(
            'Your AI-powered writing and coding workspace.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 15),
          Wrap(
            spacing: 10,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.description_outlined, size: 17),
                label: const Text('Document Mode'),
                selected: canvasMode == 'Document',
                selectedColor: op(purple, 0.5),
                onSelected: canvasBusy
                    ? null
                    : (_) => setState(() => canvasMode = 'Document'),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.code, size: 17),
                label: const Text('Code Mode'),
                selected: canvasMode == 'Code',
                selectedColor: op(cyan, 0.4),
                onSelected: canvasBusy
                    ? null
                    : (_) => setState(() => canvasMode = 'Code'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          buildPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome, color: cyan),
                    SizedBox(width: 9),
                    Text(
                      'AI INSTRUCTIONS',
                      style: TextStyle(
                        color: cyan,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: canvasInstructionController,
                  minLines: 1,
                  maxLines: 3,
                  enabled: !canvasBusy,
                  decoration: const InputDecoration(
                    hintText: 'Tell PARRY AI what to write or change...',
                    prefixIcon: Icon(Icons.edit_note),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: canvasBusy
                        ? null
                        : () => runCanvasAI('Write'),
                    icon: const Icon(Icons.bolt),
                    label: const Text('Ask PARRY AI'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: purple,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'EDITOR',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),
              Text(
                canvasMode.toUpperCase(),
                style: const TextStyle(
                  color: cyan,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: buildPanel(
              child: TextField(
                controller: canvasController,
                enabled: !canvasBusy,
                expands: true,
                maxLines: null,
                minLines: null,
                keyboardType: TextInputType.multiline,
                textAlignVertical: TextAlignVertical.top,
                style: TextStyle(
                  fontFamily: canvasMode == 'Code' ? 'monospace' : null,
                  fontSize: 14,
                  height: 1.6,
                  color: ink,
                ),
                decoration: InputDecoration(
                  hintText: canvasMode == 'Code'
                      ? 'Write or paste your code here...'
                      : 'Start writing your ideas here...',
                  border: InputBorder.none,
                  filled: false,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (canvasBusy)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  SizedBox(
                    height: 17,
                    width: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: cyan,
                    ),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'PARRY AI is working on your Canvas...',
                    style: TextStyle(color: cyan),
                  ),
                ],
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed:
                    canvasBusy ? null : () => runCanvasAI('Improve'),
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('Improve'),
              ),
              OutlinedButton.icon(
                onPressed:
                    canvasBusy ? null : () => runCanvasAI('Explain'),
                icon: const Icon(Icons.lightbulb_outline),
                label: const Text('Explain'),
              ),
              OutlinedButton.icon(
                onPressed:
                    canvasBusy ? null : () => runCanvasAI('Summarize'),
                icon: const Icon(Icons.summarize),
                label: const Text('Summarize'),
              ),
              OutlinedButton.icon(
                onPressed:
                    canvasBusy ? null : () => runCanvasAI('Continue'),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Continue'),
              ),
              OutlinedButton.icon(
                onPressed: canvasBusy
                    ? null
                    : () => copyText(canvasController.text),
                icon: const Icon(Icons.copy),
                label: const Text('Copy'),
              ),
              OutlinedButton.icon(
                onPressed: canvasBusy
                    ? null
                    : () {
                        canvasController.clear();
                        canvasInstructionController.clear();
                        showMessage('Canvas cleared.');
                      },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Clear'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // EXECUTION TRACE

  Widget buildTracePage() {
    return Padding(
      padding: const EdgeInsets.all(25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Execution Trace',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Monitor PARRY AI activity and operations.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: buildPanel(
              child: traceLogs.isEmpty
                  ? const Center(child: Text('No activity yet.'))
                  : ListView.builder(
                      itemCount: traceLogs.length,
                      itemBuilder: (context, index) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: SelectableText(
                            traceLogs[index],
                            style: const TextStyle(
                              color: inkBody,
                              fontSize: 12,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: () => copyText(traceLogs.join('\n')),
                icon: const Icon(Icons.copy),
                label: const Text('Copy Trace'),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() => traceLogs.clear()),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Clear Trace'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // FINAL OUTPUT

  Widget buildOutputPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Final Output',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Your combined PARRY AI result.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 20),
          buildPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome, color: cyan),
                    SizedBox(width: 10),
                    Text(
                      'PARRY AI ANSWER',
                      style: TextStyle(
                        color: cyan,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SelectableText(
                  finalAnswer.isEmpty
                      ? 'Your final answer will appear here after a comparison.'
                      : finalAnswer,
                  style: const TextStyle(height: 1.7),
                ),
                if (finalAnswer.isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Copy answer',
                          onPressed: () => copyText(finalAnswer),
                          icon: const Icon(Icons.copy),
                        ),
                        IconButton(
                          tooltip: 'Clear output',
                          onPressed: () {
                            setState(() {
                              finalAnswer = '';
                              outputResults.clear();
                            });
                          },
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 25),
          const Text(
            'INDIVIDUAL MODEL RESPONSES',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 13),
          if (outputResults.isEmpty)
            buildPanel(
              child: const Text('No model responses available yet.'),
            )
          else
            ...outputResults.map((result) {
              final isMap = result is Map;
              final name = isMap
                  ? (result['model'] ?? 'AI Model').toString()
                  : 'AI Model';
              final success = isMap && result['success'] == true;
              final response = isMap
                  ? (result['answer'] ??
                          result['response'] ??
                          result['error'] ??
                          'No response')
                      .toString()
                  : result.toString();

              return Padding(
                padding: const EdgeInsets.only(bottom: 13),
                child: buildPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            success
                                ? Icons.check_circle
                                : Icons.error_outline,
                            color: success
                                ? const Color(0xFF059669)
                                : const Color(0xFFD97706),
                            size: 18,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              name,
                              style: const TextStyle(
                                color: cyan,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text(
                            success ? 'SUCCESS' : 'FAILED',
                            style: TextStyle(
                              color: success
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFD97706),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SelectableText(
                        response,
                        style: const TextStyle(height: 1.5),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Copy response',
                          onPressed: () => copyText(response),
                          icon: const Icon(Icons.copy, size: 17),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  // WEB SEARCH

  Widget buildWebSearchPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(25),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Web Search',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Search the live web using PARRY AI and Tavily.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 20),
              buildPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.travel_explore, color: cyan),
                        SizedBox(width: 10),
                        Text(
                          'LIVE WEB SEARCH',
                          style: TextStyle(
                            color: cyan,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: webQueryController,
                      onSubmitted: (_) {
                        if (!webSearchLoading) performWebSearch();
                      },
                      decoration: InputDecoration(
                        hintText: 'What do you want to search?',
                        prefixIcon: const Icon(Icons.search, color: cyan),
                        suffixIcon: IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            webQueryController.clear();
                            setState(() {
                              webSearchSources = [];
                              webSearchError = '';
                              webSearchMessage = '';
                            });
                          },
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                    const SizedBox(height: 15),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed:
                            webSearchLoading ? null : performWebSearch,
                        icon: webSearchLoading
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.travel_explore),
                        label: Text(
                          webSearchLoading
                              ? 'Searching the web...'
                              : 'Search the Web',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: purple,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Row(
                      children: [
                        Icon(Icons.lock_outline,
                            color: muted, size: 14),
                        SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Search results are retrieved through your PARRY AI backend.',
                            style: TextStyle(
                              color: muted,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              if (webSearchLoading)
                buildPanel(
                  child: const Column(
                    children: [
                      CircularProgressIndicator(color: cyan),
                      SizedBox(height: 15),
                      Text(
                        'Searching live sources...',
                        style: TextStyle(color: inkBody),
                      ),
                    ],
                  ),
                ),
              if (webSearchError.isNotEmpty)
                buildPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.error_outline, color: const Color(0xFFDC2626)),
                          SizedBox(width: 10),
                          Text(
                            'Search failed',
                            style: TextStyle(
                              color: const Color(0xFFDC2626),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SelectableText(webSearchError),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed:
                            webSearchLoading ? null : performWebSearch,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              if (!webSearchLoading &&
                  webSearchError.isEmpty &&
                  webSearchSources.isNotEmpty) ...[
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'SEARCH RESULTS',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: op(cyan, 0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: op(cyan, 0.3)),
                      ),
                      child: Text(
                        '${webSearchSources.length} sources found',
                        style: const TextStyle(color: cyan, fontSize: 11),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (webSearchMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      webSearchMessage,
                      style: const TextStyle(
                        color: muted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ...webSearchSources.asMap().entries.map((entry) {
                  final index = entry.key;
                  final source = entry.value;

                  if (source is! Map) return const SizedBox.shrink();

                  final title =
                      (source['title'] ?? 'Untitled source').toString();
                  final url = (source['url'] ?? '').toString();
                  final content =
                      (source['content'] ?? 'No description available.')
                          .toString();
                  final score = source['score'];

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 13),
                    child: HoverCard(
                      radius: 16,
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: op(purple, 0.17),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Center(
                                    child: Text(
                                      '${index + 1}',
                                      style: const TextStyle(
                                        color: cyan,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 13),
                            Text(
                              content,
                              style: const TextStyle(
                                color: inkBody,
                                height: 1.5,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (url.isNotEmpty)
                              InkWell(
                                onTap: () => openSource(url),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.open_in_new,
                                      size: 15,
                                      color: cyan,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        url,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: cyan,
                                          fontSize: 11,
                                          decoration: TextDecoration.underline,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (score != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Relevance score: ${score is num ? score.toStringAsFixed(2) : score}',
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed:
                                    url.isEmpty ? null : () => openSource(url),
                                icon: const Icon(Icons.launch, size: 16),
                                label: const Text('Open source'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
              if (!webSearchLoading &&
                  webSearchError.isEmpty &&
                  webSearchSources.isEmpty)
                buildPanel(
                  child: const Column(
                    children: [
                      Icon(Icons.public, size: 40, color: muted),
                      SizedBox(height: 12),
                      Text(
                        'Ready to search',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      SizedBox(height: 7),
                      Text(
                        'Enter a topic above to retrieve live web results and source links.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: muted,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // BACKEND PAGE

  Widget buildBackendPage() {
    return Padding(
      padding: const EdgeInsets.all(25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Backend Control',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Check the connection between Flutter and your server.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 20),
          buildPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.cloud_outlined, color: cyan),
                    SizedBox(width: 10),
                    Text(
                      'SERVER STATUS',
                      style: TextStyle(
                        color: cyan,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SelectableText(backendStatus),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: backendTesting ? null : testBackend,
                  icon: backendTesting
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_sync),
                  label: Text(
                    backendTesting ? 'Testing...' : 'Test Connection',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: modelsLoading ? null : loadModels,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh Model Catalogue'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // PANEL

  Widget buildPanel({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

// HOVER ANIMATION CARD

class HoverCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool active;
  final double radius;

  const HoverCard({
    super.key,
    required this.child,
    this.onTap,
    this.active = false,
    this.radius = 15,
  });

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  bool hovering = false;
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = hovering || widget.active;

    return MouseRegion(
      onEnter: (_) => setState(() => hovering = true),
      onExit: (_) => setState(() => hovering = false),
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      child: GestureDetector(
        onTapDown: widget.onTap == null
            ? null
            : (_) => setState(() => pressed = true),
        onTapUp: widget.onTap == null
            ? null
            : (_) => setState(() => pressed = false),
        onTapCancel: widget.onTap == null
            ? null
            : () => setState(() => pressed = false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: pressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(
              0.0,
              (!pressed && hovering) ? -2.0 : 0.0,
              0.0,
            ),
            decoration: BoxDecoration(
              color: highlighted ? const Color(0xFFEFF6FF) : panel,
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(
                color: highlighted ? purple : borderCol,
                width: widget.active ? 1.5 : 1.0,
              ),
              boxShadow: highlighted
                  ? [
                      BoxShadow(
                        color: op(purple, 0.10),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : const [
                      BoxShadow(
                        color: Color(0x060F172A),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

// ANIMATED BACKGROUND

class BackgroundPainter extends CustomPainter {
  final double progress;

  BackgroundPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 85);

    final x1 =
        size.width * (0.25 + 0.08 * math.sin(progress * 2 * math.pi));
    final y1 =
        size.height * (0.25 + 0.08 * math.cos(progress * 2 * math.pi));

    paint.color = op(purple, 0.13);
    canvas.drawCircle(Offset(x1, y1), 150, paint);

    final x2 =
        size.width * (0.8 + 0.06 * math.cos(progress * 2 * math.pi));
    final y2 =
        size.height * (0.7 + 0.06 * math.sin(progress * 2 * math.pi));

    paint.color = op(cyan, 0.09);
    canvas.drawCircle(Offset(x2, y2), 130, paint);
  }

  @override
  bool shouldRepaint(covariant BackgroundPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
