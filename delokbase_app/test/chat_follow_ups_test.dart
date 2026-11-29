import 'package:delokbase_app/data/ai/prompts.dart';
import 'package:delokbase_app/domain/models.dart';
import 'package:delokbase_app/domain/services.dart';
import 'package:delokbase_app/features/inspection/report_chat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('follow-ups skip questions already asked, case-insensitively', () {
    final turns = [
      const ChatTurn(fromUser: true, text: '  who inspected it, AND when? '),
      const ChatTurn(fromUser: false, text: 'Rina, on 29 Nov.'),
    ];
    final asked = followUpQuestions(_bare, turns, max: 99);
    expect(asked, isNot(contains('Who inspected it, and when?')));
  });

  test('without findings, estimate or plan only general questions remain', () {
    expect(followUpQuestions(_bare, const [], max: 99), [
      'What is needed before the cost estimate?',
      'Who inspected it, and when?',
    ]);
  });

  test('model replies are parsed from fenced JSON, deduplicated and capped', () {
    const raw = 'Sure:\n```json\n["Which crack is widest?", " ", "which crack is widest?", "How deep is the spalling?", "Is the rebar still sound?", "Extra?"]\n```';
    expect(AiPrompts.parseQuestions(raw), [
      'Which crack is widest?',
      'How deep is the spalling?',
      'Is the rebar still sound?',
    ]);
  });

  test('bullets, numbers and trailing answers are cut; long or truncated items dropped', () {
    const raw = '["- Corrosion affects more steel? Yes, report says it does.", '
        '"2. Is the crack near a critical area?", '
        '"• Are repair costs high?", '
        '"What does the report say about the long term structural durability of the beam?", '
        '"Which photo shows the rust..."]';
    expect(AiPrompts.parseQuestions(raw), [
      'Corrosion affects more steel?',
      'Is the crack near a critical area?',
      'Are repair costs high?',
    ]);
  });

  test('a reply without questions is a FormatException, so the cloud or fallback takes over', () {
    expect(() => AiPrompts.parseQuestions('I cannot help with that.'), throwsFormatException);
    expect(() => AiPrompts.parseQuestions('[]'), throwsFormatException);
  });

  test('at most three are offered', () {
    expect(followUpQuestions(_bare, const [], max: 1), hasLength(1));
  });
}

final _bare = Inspection(
  id: 'i1',
  objectName: 'Thamrin Bridge',
  location: 'Jakarta',
  status: InspectionStatus.reviewReady,
  createdAt: DateTime(2026, 11, 29),
);
