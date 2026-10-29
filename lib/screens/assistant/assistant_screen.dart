import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_theme.dart';
import '../../config/gemini_config.dart';
import '../../services/gemini_service.dart';
import '../../services/guide_service.dart';
import '../../services/assistant_settings_service.dart';

// ─────────────────────────────────────────────
//  Data model
// ─────────────────────────────────────────────

class _Message {
  _Message({
    required this.text,
    required this.isUser,
    this.isTyping = false,
    DateTime? time,
  }) : time = time ?? DateTime.now();

  final String text;
  final bool isUser;
  final bool isTyping;
  final DateTime time;
}

class _AssistantSettingsDraft {
  const _AssistantSettingsDraft({required this.apiKey, required this.settings});

  final String apiKey;
  final AssistantSettings settings;
}

// ─────────────────────────────────────────────
//  Screen
// ─────────────────────────────────────────────

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final List<_Message> _messages = [];
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isConfigured = false;
  bool _isStreaming = false;
  StreamSubscription<GuideMessage>? _guideSub;

  static const _suggestions = [
    'Gare Routière → Plateau',
    'Yopougon → Marcory',
    'Université Félix → Treichville',
  ];

  @override
  void initState() {
    super.initState();
    _initAssistant();
  }

  @override
  void dispose() {
    _guideSub?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initAssistant() async {
    final ready = await GeminiService.init();
    GuideService().start();

    if (!mounted) return;
    setState(() => _isConfigured = ready);
    if (_messages.isEmpty) {
      setState(() {
        _messages.add(_Message(
          text: "Salut ! 👋 Je suis TransitBot.\n"
              "Dis-moi d'où tu pars et où tu veux aller à Abidjan, "
              "je te propose le meilleur trajet en Woro-Woro, Gbaka, SOTRA ou Yango.",
          isUser: false,
        ));
      });
    }
  }

  Future<void> _envoyer([String? preset]) async {
    final text = (preset ?? _controller.text).trim();
    if (text.isEmpty || _isStreaming) return;

    _controller.clear();
    setState(() {
      _messages.add(_Message(text: text, isUser: true));
      _isStreaming = true;
      _messages.add(_Message(text: '', isUser: false, isTyping: true));
    });
    _scrollToBottom();

    final assistantIndex = _messages.length - 1;
    String ctx;
    try {
      ctx = await _buildContext();
    } catch (_) {
      ctx = 'TransitBot répond en français et aide pour les déplacements à Abidjan.';
    }
    if (!mounted) return;

    await _guideSub?.cancel();
    GuideService().start();

    _guideSub = GuideService().askQuestionStream(text, context: ctx).listen(
      (msg) {
        if (!mounted) return;
        setState(() {
          _messages[assistantIndex] = _Message(
            text: msg.text.isEmpty ? '⚠️ Pas de réponse.' : msg.text,
            isUser: false,
          );
        });
        _scrollToBottom();
      },
      onDone: () { if (mounted) setState(() => _isStreaming = false); },
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _messages[assistantIndex] = _Message(
            text: '⚠️ Réponse indisponible.',
            isUser: false,
          );
          _isStreaming = false;
        });
      },
    );
  }

  Future<String> _buildContext() async {
    final settings = await AssistantSettingsService.load();
    final h = DateTime.now().hour;
    final p = h < 9 ? 'matin' : h < 17 ? 'journée' : h < 21 ? 'soir' : 'nuit';
    return 'Heure : ${h}h. Période : $p. '
        'Position utilisateur : non renseignée. '
        'Transport préféré : ${settings.preferredTransport}. '
        'Style de réponse : ${settings.responseStyle}.';
  }

  void _resetConversation() {
    GeminiService.resetChat();
    setState(() {
      _messages
        ..clear()
        ..add(_Message(
          text: "Conversation réinitialisée. Comment puis-je t'aider ?",
          isUser: false,
        ));
    });
  }

  Future<void> _ouvrirReglages() async {
    final initialSettings = await AssistantSettingsService.load();
    final keyController = TextEditingController(text: await GeminiConfig.apiKey);
    final modelController = TextEditingController(text: initialSettings.model);
    if (!mounted) {
      keyController.dispose();
      modelController.dispose();
      return;
    }
    var temperature = initialSettings.temperature;
    var maxTokens = initialSettings.maxOutputTokens;
    var transport = initialSettings.preferredTransport;
    var responseStyle = initialSettings.responseStyle;
    final result = await showDialog<_AssistantSettingsDraft>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Paramètres du chatbot'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Clé API Gemini', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: keyController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      hintText: 'AIza...',
                      prefixIcon: Icon(Icons.key),
                      helperText: 'Enregistrée uniquement sur cet appareil.',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Modèle Gemini'),
                  TextField(
                    controller: modelController,
                    decoration: const InputDecoration(
                      hintText: 'gemini-flash-latest',
                      helperText: 'Nom du modèle accessible avec ta clé.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(child: Text('Créativité')),
                      Text(temperature.toStringAsFixed(1)),
                    ],
                  ),
                  Slider(
                    value: temperature.clamp(0, 2).toDouble(),
                    min: 0,
                    max: 2,
                    divisions: 20,
                    label: temperature.toStringAsFixed(1),
                    onChanged: (value) => setDialogState(() => temperature = value),
                  ),
                  DropdownButtonFormField<int>(
                    initialValue: maxTokens,
                    decoration: const InputDecoration(labelText: 'Longueur maximale'),
                    items: const [256, 512, 1024, 2048]
                        .map((value) => DropdownMenuItem(value: value, child: Text('$value jetons')))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setDialogState(() => maxTokens = value);
                    },
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: transport,
                    decoration: const InputDecoration(labelText: 'Transport préféré'),
                    items: const ['SOTRA', 'Gbaka', 'Woro-Woro', 'Yango', 'Aucun']
                        .map((value) => DropdownMenuItem(value: value, child: Text(value)))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setDialogState(() => transport = value);
                    },
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: responseStyle,
                    decoration: const InputDecoration(labelText: 'Style des réponses'),
                    items: const [
                      DropdownMenuItem(value: 'Concise', child: Text('Concises')),
                      DropdownMenuItem(value: 'Simple', child: Text('Mots simples')),
                      DropdownMenuItem(value: 'Detaillee', child: Text('Détaillées')),
                    ],
                    onChanged: (value) {
                      if (value != null) setDialogState(() => responseStyle = value);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                _AssistantSettingsDraft(
                  apiKey: keyController.text.trim(),
                  settings: AssistantSettings(
                    model: modelController.text.trim().isEmpty
                        ? 'gemini-flash-latest'
                        : modelController.text.trim(),
                    temperature: temperature,
                    maxOutputTokens: maxTokens,
                    preferredTransport: transport,
                    responseStyle: responseStyle,
                  ),
                ),
              ),
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (result != null) {
      if (result.apiKey.isEmpty) {
        await GeminiConfig.clearApiKey();
      } else {
        await GeminiConfig.setApiKey(result.apiKey);
      }
      await AssistantSettingsService.save(result.settings);
      final ok = await GeminiService.init();
      if (!mounted) return;
      setState(() => _isConfigured = ok);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ok
              ? 'Paramètres enregistrés. Le modèle sera vérifié au prochain message.'
              : 'Paramètres enregistrés. TransitBot utilisera les réponses hors ligne.'),
        ));
      }
    }
    keyController.dispose();
    modelController.dispose();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 80), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ── build ─────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkBg : const Color(0xFFF5F5F5),
      appBar: _buildAppBar(isDark),
      body: SafeArea(
      child: Column(children: [
        // API-key warning banner
        if (!_isConfigured) _ApiBanner(onConfigure: _ouvrirReglages),

         // Message list
         Flexible(
           fit: FlexFit.loose,
           child: ConstrainedBox(
             constraints: BoxConstraints(
               maxHeight: MediaQuery.of(context).size.height * 0.5,
             ),
             child: ListView.builder(
               controller: _scrollController,
               padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
               itemCount: _messages.length,
               itemBuilder: (_, i) => _MessageBubble(
                 message: _messages[i],
                 isDark: isDark,
               ),
             ),
           ),
         ),

          // Suggestions + input bar (scrollable when space is limited)
          if (_messages.length <= 2)
            Flexible(
              fit: FlexFit.loose,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.45,
                ),
                child: _SuggestionRow(
                  suggestions: _suggestions,
                  onTap: (s) => _envoyer(s),
                ),
              ),
            ),

          // Input bar
          Flexible(
            fit: FlexFit.loose,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 120),
              child: _InputBar(
                controller: _controller,
                isStreaming: _isStreaming,
                onSend: () => _envoyer(),
              ),
            ),
          ),
      ]),
    ),
  );
}

  PreferredSizeWidget _buildAppBar(bool isDark) {
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.pop(context),
      ),
      titleSpacing: 0,
      title: Row(children: [
        // Robot avatar with green dot
        Stack(children: [
          const CircleAvatar(
            radius: 20,
            backgroundImage: AssetImage('assets/images/transitbot_avatar.png'),
            backgroundColor: Colors.transparent,
          ),
          Positioned(
            right: 0, bottom: 0,
            child: Container(
              width: 10, height: 10,
              decoration: BoxDecoration(
                color: const Color(0xFF34A853),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark ? AppTheme.darkBg : Colors.white,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ]),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
            'TransitBot',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          Text(
            _isConfigured ? 'Gemini prêt' : 'Mode hors ligne',
            style: TextStyle(
              fontSize: 12,
              color: _isConfigured ? const Color(0xFF34A853) : Colors.orange,
              fontWeight: FontWeight.w500,
            ),
          ),
        ]),
      ]),
      actions: [
        IconButton(tooltip: 'Recherche', icon: const Icon(Icons.search), onPressed: () => Navigator.pop(context)),
        IconButton(tooltip: 'Réinitialiser', icon: const Icon(Icons.refresh), onPressed: _isStreaming ? null : _resetConversation),
        IconButton(
          tooltip: 'Options',
          icon: const Icon(Icons.more_vert),
          onPressed: _isStreaming ? null : _ouvrirReglages,
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
//  Message bubble
// ─────────────────────────────────────────────

class _MessageBubble extends StatefulWidget {
  const _MessageBubble({required this.message, required this.isDark});
  final _Message message;
  final bool isDark;

  @override
  State<_MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<_MessageBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))..forward();
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _slide = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  String _formatTime(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final msg = widget.message;
    final isDark = widget.isDark;
    final isUser = msg.isUser;

    final bubbleColor = isUser
        ? AppTheme.primary
        : (isDark ? AppTheme.darkSurfaceBright : Colors.white);

    final textColor = isUser
        ? Colors.white
        : (isDark ? AppTheme.darkTextPrimary : const Color(0xFF1A1A1A));

    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              // Bot avatar
              if (!isUser) ...[
                CircleAvatar(
                  radius: 18,
                  backgroundColor: isDark ? Colors.white12 : Colors.white,
                  child: const Text('🤖', style: TextStyle(fontSize: 16)),
                ),
                const SizedBox(width: 8),
              ],

              // Bubble
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.72,
                  ),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                    decoration: BoxDecoration(
                      color: bubbleColor,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(18),
                        topRight: const Radius.circular(18),
                        bottomLeft: Radius.circular(isUser ? 18 : 4),
                        bottomRight: Radius.circular(isUser ? 4 : 18),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Bot name label
                        if (!isUser && !msg.isTyping) ...[
                          RichText(
                            text: const TextSpan(
                              text: 'TransitBot',
                              style: TextStyle(
                                color: AppTheme.primary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],

                        // Body
                        if (msg.isTyping)
                          _TypingIndicator()
                        else
                          ClipRect(
                            child: SelectableText(
                              msg.text,
                              style: TextStyle(color: textColor, fontSize: 14, height: 1.45),
                            ),
                          ),

                        // Timestamp row
                        if (!msg.isTyping) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                            children: [
                              Text(
                                _formatTime(msg.time),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isUser
                                      ? Colors.white.withValues(alpha: 0.7)
                                      : (isDark ? AppTheme.darkTextTertiary : Colors.black38),
                                ),
                              ),
                              if (isUser) ...[
                                const SizedBox(width: 4),
                                Icon(Icons.done_all, size: 14, color: Colors.white.withValues(alpha: 0.7)),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // Spacer for bot messages (right side)
              if (!isUser) const SizedBox(width: 40),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
//  Typing indicator
// ─────────────────────────────────────────────

class _TypingIndicator extends StatefulWidget {
  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with TickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'TransitBot est en train de réfléchir ...',
          style: TextStyle(fontSize: 13, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: _ctrl,
                curve: Interval(i * 0.25, (i * 0.25 + 0.5).clamp(0.0, 1.0), curve: Curves.easeInOut),
              ),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: 8, height: 8,
                decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle),
              ),
            );
          }),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
//  Suggestion chips row
// ─────────────────────────────────────────────

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({required this.suggestions, required this.onTap});
  final List<String> suggestions;
  final void Function(String) onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16, bottom: 6),
          child: Text(
            'Suggestions',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? AppTheme.darkTextSecondary : Colors.black54,
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: suggestions.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              return GestureDetector(
                onTap: () => onTap(suggestions[i]),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.darkSurfaceBright : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.directions_bus_rounded, size: 14, color: AppTheme.primary),
                    const SizedBox(width: 6),
                    Text(suggestions[i], style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis, maxLines: 1),
                  ]),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

// ─────────────────────────────────────────────
//  API key warning banner
// ─────────────────────────────────────────────

class _ApiBanner extends StatelessWidget {
  const _ApiBanner({required this.onConfigure});
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppTheme.warning.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        const Icon(Icons.info_outline, size: 16, color: AppTheme.warning),
        const SizedBox(width: 8),
        const Expanded(child: Text('Clé API Gemini non configurée.', style: TextStyle(fontSize: 12))),
        TextButton(onPressed: onConfigure, child: const Text('Configurer')),
      ]),
    );
  }
}

// ─────────────────────────────────────────────
//  Input bar
// ─────────────────────────────────────────────

class _InputBar extends StatelessWidget {
  const _InputBar({required this.controller, required this.isStreaming, required this.onSend});
  final TextEditingController controller;
  final bool isStreaming;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppTheme.darkSurfaceBright : Colors.white;
    final barBg = isDark ? AppTheme.darkSurface : Colors.white;

    return Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
        decoration: BoxDecoration(
          color: barBg,
          border: Border(top: BorderSide(color: isDark ? AppTheme.darkStroke : Colors.grey.shade200)),
        ),
        child: Row(children: [
          // + button
          _CircleIconBtn(
            icon: Icons.add,
            color: isDark ? AppTheme.darkTextSecondary : Colors.black54,
            bgColor: isDark ? AppTheme.darkSurfaceBright : const Color(0xFFF0F0F0),
            onTap: () {},
          ),
          const SizedBox(width: 8),

          // Text field
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    onSubmitted: (_) => onSend(),
                    textInputAction: TextInputAction.send,
                    minLines: 1, maxLines: 4,
                    decoration: InputDecoration(
                      hintText: 'Écris ton message...',
                      hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                      filled: false,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  ),
                ),
                // Emoji button
                IconButton(
                  icon: Icon(Icons.sentiment_satisfied_alt_outlined, color: Colors.grey.shade400, size: 22),
                  onPressed: () {},
                  padding: const EdgeInsets.only(right: 4),
                  constraints: const BoxConstraints(),
                ),
                const SizedBox(width: 4),
              ]),
            ),
          ),
          const SizedBox(width: 8),

          // Send / loading button
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: isStreaming
                ? Container(
                    key: const ValueKey('loading'),
                    width: 46, height: 46,
                    padding: const EdgeInsets.all(12),
                    child: const CircularProgressIndicator(strokeWidth: 2.5, color: AppTheme.primary),
                  )
                : _CircleIconBtn(
                    key: const ValueKey('send'),
                    icon: Icons.send_rounded,
                    color: Colors.white,
                    bgColor: AppTheme.primary,
                    size: 46,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      onSend();
                    },
                  ),
          ),
      ]),
    );
  }
}

class _CircleIconBtn extends StatelessWidget {
  const _CircleIconBtn({
    super.key,
    required this.icon,
    required this.color,
    required this.bgColor,
    this.size = 40,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color bgColor;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size, height: size,
        decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
        child: Icon(icon, color: color, size: size * 0.43),
      ),
    );
  }
}
