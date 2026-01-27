class OpenAiOption {
  Character character;
  List<String> guidance;
  bool log;
  String gptModel;
  double silenceThreshold;
  int silenceDuration;
  int maxRecordingDuration;

  OpenAiOption({
    required this.character,
    required this.guidance,
    required this.log,
    this.gptModel = 'gpt-5.2',
    this.silenceThreshold = -10.0, // adjusted default, user can override
    this.silenceDuration = 1500, // in ms
    this.maxRecordingDuration = 30, // in seconds
  });
}

enum Character {
  house('Respond like House in the famous tv series'),
  funny('Answer in funny way'),
  none('none'),
  ;

  final String characterPrompt;

  const Character(this.characterPrompt);
}
