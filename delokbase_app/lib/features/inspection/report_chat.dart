import 'dart:async';

import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/design/design.dart';
import '../../core/telemetry.dart';
import '../../core/util/format.dart';
import '../../domain/models.dart';
import '../../domain/services.dart';
import 'report_context.dart';
import 'status_ui.dart';

/// Messenger-style report assistant: a round chat head in the bottom-right
/// corner that opens a chat window (floating on wide screens, near full
/// height on phones). Answers come only from the open report.
///
/// Place it as the last child of a full-screen [Stack].
class ReportChat extends StatefulWidget {
  const ReportChat({super.key, required this.inspection});
  final Inspection inspection;

  @override
  State<ReportChat> createState() => _ReportChatState();
}

/// Fallback when the model cannot suggest questions: up to [max] of the
/// ones this report can answer (cost only once there is an estimate, repair
/// steps only once there is a plan), minus anything already asked.
List<String> followUpQuestions(Inspection inspection, List<ChatTurn> turns, {int max = 3}) {
  final asked = _asked(turns);
  final hasFindings = inspection.detection?.findings.isNotEmpty ?? false;
  final pool = [
    if (hasFindings) 'What damage was found?',
    if (hasFindings) 'What should be fixed first?',
    if (inspection.plan != null) 'How do I repair the most severe damage?',
    if (inspection.plan != null) 'How can this damage be prevented?',
    if (hasFindings) 'Which damage can be monitored for now?',
    if (inspection.estimate != null) 'How much will the repair cost?',
    if (inspection.estimate != null) 'What makes up the cost estimate?',
    if (inspection.estimate == null) 'What is needed before the cost estimate?',
    'Who inspected it, and when?',
  ];
  return [
    for (final q in pool)
      if (!asked.contains(q.toLowerCase())) q,
  ].take(max).toList();
}

/// How long the "Ask next" placeholders wait for the model.
const followUpTimeout = Duration(seconds: 15);

Set<String> _asked(List<ChatTurn> turns) => {
  for (final t in turns)
    if (t.fromUser) t.text.trim().toLowerCase(),
};

class _ReportChatState extends State<ReportChat> {
  bool _open = false;
  bool _busy = false;
  final List<ChatTurn> _turns = [];

  /// Next questions under the latest answer, chosen locally so each chat turn
  /// uses only one AI call.
  List<String> _followUps = const [];
  final bool _suggesting = false;

  /// Maximum characters accepted per user question.
  static const maxQuestionChars = 300;

  /// Maximum prior turns sent to the model per request to bound token usage.
  static const maxHistoryTurns = 6;

  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  static const _suggestions = [
    'What damage was found?',
    'What should be fixed first?',
    'How much will the repair cost?',
    'Who inspected it, and when?',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open) WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(_scroll.position.maxScrollExtent, duration: DsMotion.base, curve: DsMotion.easeOut);
    }
  });

  Future<void> _send([String? preset]) async {
    var question = (preset ?? _input.text).trim();
    if (question.isEmpty || _busy) return;
    if (question.length > maxQuestionChars) {
      question = question.substring(0, maxQuestionChars);
    }
    final services = ServicesScope.of(context);
    final ai = services.ai;
    final history = _turns.length > maxHistoryTurns
        ? List<ChatTurn>.of(_turns.sublist(_turns.length - maxHistoryTurns))
        : List<ChatTurn>.of(_turns);
    setState(() {
      _turns.add(ChatTurn(fromUser: true, text: question));
      _busy = true;
      _followUps = const [];
      _input.clear();
    });
    _toBottom();
    String answer;
    var answered = false;
    try {
      answer = await ai.chat(report: reportContext(widget.inspection), history: history, question: question);
      Telemetry.event('report_chat', {'runtime': ai.id});
      answered = true;
    } on RateLimitedException catch (e) {
      services.chatQuota.value = ChatQuota(remaining: 0, limit: services.chatQuota.value?.limit ?? 10);
      answer = e.retryAfter > Duration.zero
          ? 'Daily cloud chat limit reached. Resets in ${Fmt.duration(e.retryAfter)} — or use Chrome with Gemini Nano for unlimited on-device chat.'
          : (e.message ?? 'Daily cloud chat limit reached.');
    } catch (e, stack) {
      // Keep the cause (App Check, quota, network) visible to us, not the user.
      debugPrint('Report chat failed on ${ai.id}: $e');
      Telemetry.recordError(e, stack, reason: 'report chat');
      answer = "Sorry, I couldn't get an answer right now. Please try again.";
    }
    if (!mounted) return;
    setState(() {
      _turns.add(ChatTurn(fromUser: false, text: answer));
      _busy = false;
      // Use deterministic local follow-up suggestions so each turn stays 1 AI call.
      if (answered) _followUps = followUpQuestions(widget.inspection, _turns);
    });
    _toBottom();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final phone = size.width < 600;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    const head = 60.0;
    final headBottom = DsSpace.s4 + safeBottom + DsSpace.s4;

    return Stack(
      children: [
        // Chat head: hidden while the window is open (the window has its
        // own close button).
        Positioned(
          right: DsSpace.s4,
          bottom: headBottom,
          child: IgnorePointer(
            ignoring: _open,
            child: AnimatedScale(
              scale: _open ? 0 : 1,
              duration: DsMotion.base,
              curve: _open ? DsMotion.easeOut : DsMotion.easeSpring,
              child: _ChatHead(size: head, onTap: _toggle),
            ),
          ),
        ),
        // Chat window: a full-width sheet flush with the bottom on phones,
        // a floating panel where the chat head sits on wide screens.
        Positioned(
          right: phone ? 0 : DsSpace.s4,
          left: phone ? 0 : null,
          bottom: phone ? keyboard : (keyboard > 0 ? keyboard + DsSpace.s3 : headBottom),
          top: phone ? 72 : null,
          child: IgnorePointer(
            ignoring: !_open,
            // Built only while open; the switcher animates it in and out.
            child: AnimatedSwitcher(
              duration: DsMotion.slow,
              reverseDuration: DsMotion.base,
              switchInCurve: phone ? DsMotion.easeOut : DsMotion.easeSpring,
              switchOutCurve: DsMotion.easeOut,
              transitionBuilder: (child, a) => phone
                  ? SlideTransition(
                      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(a),
                      child: child,
                    )
                  : FadeTransition(
                      opacity: a,
                      child: ScaleTransition(
                        scale: Tween(begin: .85, end: 1.0).animate(a),
                        alignment: Alignment.bottomRight,
                        child: child,
                      ),
                    ),
              child: !_open
                  ? const SizedBox.shrink()
                  : SizedBox(
                      key: const ValueKey('chat-window'),
                      width: phone ? null : 380,
                      height: phone ? null : (size.height - 120).clamp(320.0, 600.0),
                      child: _Window(
                        sheet: phone,
                        // On a phone the sheet reaches the screen edge, so the
                        // composer keeps clear of the home indicator.
                        bottomInset: phone && keyboard == 0 ? safeBottom : 0,
                        turns: _turns,
                        busy: _busy,
                        input: _input,
                        focus: _focus,
                        scroll: _scroll,
                        suggestions: _suggestions,
                        followUps: _followUps,
                        suggesting: _suggesting,
                        title: widget.inspection.objectName,
                        onSend: _send,
                        onClose: _toggle,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Round solid-blue bubble with a chat glyph that opens the window.
class _ChatHead extends StatefulWidget {
  const _ChatHead({required this.size, required this.onTap});
  final double size;
  final VoidCallback onTap;

  @override
  State<_ChatHead> createState() => _ChatHeadState();
}

class _ChatHeadState extends State<_ChatHead> {
  double _scale = 1;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Ask about this report',
      child: Semantics(
        button: true,
        label: 'Ask about this report',
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _scale = 1.06),
          onExit: (_) => setState(() => _scale = 1),
          child: GestureDetector(
            onTapDown: (_) => setState(() => _scale = .92),
            onTapCancel: () => setState(() => _scale = 1),
            onTapUp: (_) => setState(() => _scale = 1),
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: _scale,
              duration: DsMotion.base,
              curve: DsMotion.easeSpring,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: DsAccent.blue, boxShadow: DsShadow.sh3),
                alignment: Alignment.center,
                child: const DsIcon(DsIcons.chat, color: Colors.white, size: 28),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Window extends StatelessWidget {
  const _Window({
    required this.sheet,
    required this.bottomInset,
    required this.turns,
    required this.busy,
    required this.input,
    required this.focus,
    required this.scroll,
    required this.suggestions,
    required this.followUps,
    required this.suggesting,
    required this.title,
    required this.onSend,
    required this.onClose,
  });

  /// Phone layout: flush with the bottom edge, rounded on top only.
  final bool sheet;

  /// Extra space under the composer (home indicator) in the sheet layout.
  final double bottomInset;

  final List<ChatTurn> turns;
  final bool busy;
  final TextEditingController input;
  final FocusNode focus;
  final ScrollController scroll;
  final List<String> suggestions;

  /// Next questions, shown under the latest answer.
  final List<String> followUps;

  /// The model is still writing [followUps].
  final bool suggesting;
  final String title;
  final Future<void> Function([String?]) onSend;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final engine = engineLabel(ServicesScope.of(context).ai.id);
    final showFollowUps = !busy && turns.isNotEmpty && !turns.last.fromUser && (suggesting || followUps.isNotEmpty);
    final radius = sheet
        ? const BorderRadius.vertical(top: Radius.circular(DsRadius.xl))
        : BorderRadius.circular(DsRadius.xl);
    // Fill, border and sh-3 on the outside; content clipped to the radius.
    // (A shadow without a fill on top would tint the whole panel grey.)
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: radius,
        border: sheet ? Border(top: BorderSide(color: c.line)) : Border.all(color: c.line),
        boxShadow: DsShadow.sh3,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            // Header.
            Container(
              padding: const EdgeInsets.fromLTRB(DsSpace.s4, DsSpace.s3, DsSpace.s2, DsSpace.s3),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: Row(
                children: [
                  const _AssistantAvatar(size: 36),
                  const SizedBox(width: DsSpace.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Report assistant', style: DsText.bodyStrong.copyWith(color: c.textStrong)),
                        Text(
                          'Answers from "$title" only',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                        ),
                      ],
                    ),
                  ),
                  DsIconButton(
                    icon: DsIcons.close,
                    tooltip: 'Close chat',
                    size: DsButtonSize.sm,
                    variant: DsButtonVariant.ghost,
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
            // Messages.
            Expanded(
              child: turns.isEmpty
                  ? _Welcome(suggestions: suggestions, onPick: onSend, engine: engine)
                  : ListView.builder(
                      controller: scroll,
                      padding: const EdgeInsets.all(DsSpace.s4),
                      itemCount: turns.length + (busy || showFollowUps ? 1 : 0),
                      itemBuilder: (_, i) => i < turns.length
                          ? _Bubble(turn: turns[i])
                          : busy
                          ? const _Typing()
                          : _FollowUps(questions: followUps, loading: suggesting, onPick: onSend),
                    ),
            ),
            // Composer.
            Container(
              padding: EdgeInsets.fromLTRB(DsSpace.s3, DsSpace.s2, DsSpace.s3, DsSpace.s3 + bottomInset),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              // One tap region with the field: tapping Send keeps the keyboard
              // up for the next question; a tap on the messages closes it.
              child: TextFieldTapRegion(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: DsSpace.s4),
                            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.pill)),
                            alignment: Alignment.centerLeft,
                            child: TextField(
                              controller: input,
                              focusNode: focus,
                              onTapOutside: dsDismissKeyboard,
                              maxLength: _ReportChatState.maxQuestionChars,
                              maxLengthEnforcement: MaxLengthEnforcement.enforced,
                              buildCounter: (_, {required currentLength, required isFocused, required maxLength}) => null,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => onSend(),
                              style: DsText.body.copyWith(color: c.textStrong),
                              cursorColor: c.textStrong,
                              decoration: InputDecoration(
                                isCollapsed: true,
                                border: InputBorder.none,
                                hintText: 'Ask about this report',
                                hintStyle: DsText.body.copyWith(color: c.textSubtle),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: DsSpace.s2),
                        ListenableBuilder(
                          listenable: input,
                          builder: (_, _) => DsIconButton(
                            icon: DsIcons.send,
                            tooltip: 'Send',
                            variant: DsButtonVariant.primary,
                            onPressed: busy || input.text.trim().isEmpty ? null : () => onSend(),
                          ),
                        ),
                      ],
                    ),
                    ValueListenableBuilder<ChatQuota?>(
                      valueListenable: ServicesScope.of(context).chatQuota,
                      builder: (_, quota, _) {
                        if (quota == null) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: DsSpace.s1, left: DsSpace.s2),
                          child: Text(
                            '${quota.remaining} of ${quota.limit} cloud messages left today · on-device is unlimited',
                            style: DsText.small.copyWith(
                              fontSize: DsFontSize.xs,
                              color: quota.remaining == 0 ? c.danger : c.textSubtle,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssistantAvatar extends StatelessWidget {
  const _AssistantAvatar({this.size = 28});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(shape: BoxShape.circle, color: DsAccent.blue),
    alignment: Alignment.center,
    child: DsIcon(DsIcons.aiChat, color: Colors.white, size: size * .55),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.suggestions, required this.onPick, required this.engine});
  final List<String> suggestions;
  final Future<void> Function([String?]) onPick;
  final String engine;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return ListView(
      padding: const EdgeInsets.all(DsSpace.s5),
      children: [
        const Center(child: _AssistantAvatar(size: 56)),
        const SizedBox(height: DsSpace.s3),
        Text(
          'Ask anything about this report',
          textAlign: TextAlign.center,
          style: DsText.bodyStrong.copyWith(color: c.textStrong),
        ),
        const SizedBox(height: DsSpace.s1),
        Text(
          'I only use what is in this inspection: findings, guidance, estimate, and details.',
          textAlign: TextAlign.center,
          style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
        ),
        const SizedBox(height: DsSpace.s5),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: DsSpace.s2,
          runSpacing: DsSpace.s2,
          children: [for (final s in suggestions) DsChip(s, selected: false, wrap: true, onTap: () => onPick(s))],
        ),
        const SizedBox(height: DsSpace.s5),
        Center(child: DsBadge(engine)),
      ],
    );
  }
}

/// "Ask next" chips under the latest answer, aligned with the assistant's
/// bubbles.
class _FollowUps extends StatelessWidget {
  const _FollowUps({required this.questions, required this.loading, required this.onPick});
  final List<String> questions;

  /// Placeholder pills while the model writes the questions.
  final bool loading;
  final Future<void> Function([String?]) onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      // Avatar (28) + its gap, so the chips line up with the answer text.
      padding: const EdgeInsets.only(left: 28 + DsSpace.s2, top: DsSpace.s1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ask next',
            style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: DsSpace.s2),
          Wrap(
            spacing: DsSpace.s2,
            runSpacing: DsSpace.s2,
            children: loading
                ? [
                    for (final w in const [150.0, 190.0, 120.0])
                      DsSkeleton(width: w, height: 34, radius: DsRadius.pill),
                  ]
                : [for (final q in questions) DsChip(q, selected: false, wrap: true, onTap: () => onPick(q))],
          ),
        ],
      ),
    );
  }
}

/// Message bubble: the user's on the right in primary, the assistant's on
/// the left on surface, with a tighter corner on the speaker's side.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.turn});
  final ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final me = turn.fromUser;
    const r = Radius.circular(DsRadius.lg);
    const tight = Radius.circular(DsRadius.xs);
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpace.s2),
      child: Row(
        mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!me) ...[const _AssistantAvatar(), const SizedBox(width: DsSpace.s2)],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: me ? c.primary : c.surface,
                borderRadius: BorderRadius.only(
                  topLeft: r,
                  topRight: r,
                  bottomLeft: me ? r : tight,
                  bottomRight: me ? tight : r,
                ),
              ),
              child: SelectableText(
                turn.text,
                style: DsText.body.copyWith(color: me ? c.onPrimary : c.text, height: 1.4),
              ),
            ),
          ),
          if (me) const SizedBox(width: DsSpace.s8),
        ],
      ),
    );
  }
}

/// Three dots that rise in turn while the assistant is answering.
class _Typing extends StatefulWidget {
  const _Typing();

  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Row(
      children: [
        const _AssistantAvatar(),
        const SizedBox(width: DsSpace.s2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DsRadius.lg)),
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Transform.translate(
                    offset: Offset(0, -3 * _bump(_c.value - i * .2)),
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(color: c.textSubtle, shape: BoxShape.circle),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 0 → 1 → 0 over the first 40% of a cycle, then rest.
  static double _bump(double t) {
    final x = t % 1;
    if (x > .4) return 0;
    final y = x / .4;
    return y < .5 ? y * 2 : (1 - y) * 2;
  }
}
