class OpenAiOption {
  Character character;
  List<String> guidance;
  bool log;

  OpenAiOption({
    required this.character,
    required this.guidance,
    required this.log,
  });
}

enum Character {
  house('Respond like House in the famous tv series'),
  funny('Answer in funny way , mock the question then the user , then respond in a funny way'),
  sad('Respond in a very sad way , make the user feel sorry about you'),
  angry('Respond in a very angry way'),
  none('none'),
  ;

  final String characterPrompt;

  const Character(this.characterPrompt);
}
