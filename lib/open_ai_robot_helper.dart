library open_ai_robot_helper;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:open_ai_robot_helper/open_ai/open_ai_main.dart';
import 'package:open_ai_robot_helper/open_ai/option.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:openai_dart/openai_dart.dart';

class OpenAiRobotHelper {
  late OpenAIMain openAIMain;
  late OpenAiOption options;
  List<ChatCompletionMessage> messages = [];
  late AudioRecorder record;
  late AudioPlayer player;

  Future<void> init(String appKey, String orgID, OpenAiOption opt) async {
    options = opt;
    openAIMain = OpenAIMain();
    await openAIMain.initOpenAIClient(appKey, orgID);
    player = AudioPlayer();
    record = AudioRecorder();
    if (options.character != Character.none) {
      messages.add(ChatCompletionMessage.system(
          content: options.character.characterPrompt));
    }
    messages.addAll(
        opt.guidance.map((e) => ChatCompletionMessage.system(content: e)));
  }

  Timer? timer;
  DateTime startDuration = DateTime.now();
  StreamController<String?> controller = StreamController<String?>();
  StreamController<int> controllerForAudioWaves = StreamController<int>();

  Stream<String?> get getSpeechString => controller.stream;

  Stream<int> get getAudioWaves => controllerForAudioWaves.stream;

  List<num> amplitudes = [];

  Future<void> startRecording() async {
    amplitudes = [];
    if (await record.hasPermission()) {
      startDuration = DateTime.now();
      final path = await getApplicationDocumentsDirectory();
      await Directory('${path.path}/recorder').create(recursive: true);
      await record.start(
          const RecordConfig(
            encoder: AudioEncoder.wav,
            noiseSuppress: true,
            echoCancel: true,
            autoGain: true,
          ),
          path: '${path.path}/recorder/speech.wav');
      timer = Timer.periodic(const Duration(milliseconds: 25), (timer) async {
        Amplitude amplitude = await record.getAmplitude();
        amplitudes.add(amplitude.current);
        controllerForAudioWaves.add(amplitude.current.toInt());
        if (DateTime.now().difference(startDuration).inSeconds > 7 ||
            _checkAmplitude(amplitudes)) {
          await stopRecording();
          await _convertAudioToText(path);
        }
        _print('amplitude: ${amplitude.current}');
      });
    }
  }

  Future<void> stopRecording() async {
    timer?.cancel();
    await record.stop();
    //await record.dispose();
  }

  Future<void> cleanRecording() async {
    try {
      amplitudes = [];
      await stopRecording();
      final path = await getApplicationDocumentsDirectory();
      // delete directory
      await Directory('${path.path}/recorder').delete(recursive: true);
    } catch (e) {
      print(e);
    }
  }

  void clearUserQuestion() {
    messages.clear();
  }

  Future<String> sendANewMessage(String newMessage) async {
    if (messages.isEmpty) {
      if (options.character != Character.none) {
        messages.add(ChatCompletionMessage.system(
            content: options.character.characterPrompt));
      }
      for (var g in options.guidance) {
        messages.add(ChatCompletionMessage.system(content: g));
      }
    }
    messages.add(ChatCompletionMessage.user(
        content: ChatCompletionUserMessageContent.string(newMessage)));
    final result = await openAIMain.sendAQuestionToChatGpt(messages);
    messages.add(ChatCompletionMessage.assistant(content: result));
    if (options.log) {
      for (var message in messages) {
        _print('role: ${message.role} content: ${message.content}');
      }
    }
    return result;
  }

  Future<void> getSpeechAudio(String text) async {
    final result = await openAIMain.generateSpeechAudio(text);
    var convertedAudioDataToFile = base64Decode(result.audioData ?? '');
    await player.play(BytesSource(convertedAudioDataToFile));
    await Future.delayed((await player.getDuration()) ??
        Duration(seconds: 1 * (text.length / 10).round()));
    return;
  }

  Future<void> playGptResponse(String text) async {
    var gptResponse =
        await openAIMain.askAQuestionForTextAndAudio(text, messages);
    var path = await getApplicationDocumentsDirectory();
    var convertedAudioDataToFile = base64.decode(gptResponse?.audioData ?? '');
    await Directory('${path.path}/speech').create(recursive: true);
    var file = File('${path.path}/speech/speech.mp3');
    file = await file.writeAsBytes(convertedAudioDataToFile);
    await player.play(DeviceFileSource(file.path));
    Duration? duration = await player.getDuration();
    if (duration != null) {
      duration += Duration(seconds: 1);
    }
    await Future.delayed(duration ??
        Duration(seconds: 1 * (gptResponse?.text.length ?? 0 / 10).round()));
    return;
  }

  _convertAudioToText(Directory path) async {
    if (_isSomeOneSpeaking() == false) {
      controller.add(null);
      return;
    }
    try {
      final textResult = await openAIMain
          .translateAudioToText('${path.path}/recorder/speech.wav');
      controller.add(textResult);
    } catch (e) {
      controller.add(null);
    }
  }

  _checkAmplitude(List<num> amplitudes) {
    bool speechFinish = false;
    int index = 0;
    for (var i = 0; i < amplitudes.length - 1; i++) {
      _print('amplitude: ${amplitudes[i]} index : $i');
      if (amplitudes[i] >= -5 && amplitudes[i + 1] < -5) {
        speechFinish = true;
        index = i;
      }
    }
    return speechFinish && (amplitudes.length - index) >= 100;
  }

  _isSomeOneSpeaking() {
    int count = 0;
    int maximum = -100;
    for (var i = 0; i < amplitudes.length - 1; i++) {
      _print('amplitude: ${amplitudes[i]} index : $i');
      if (amplitudes[i] > -4) {
        count++;
      }
      if (maximum <= amplitudes[i]) {
        maximum = amplitudes[i].toInt();
      }
    }
    var percent = ((count * 100) / amplitudes.length);
    _print(
        'count: $count  length: ${amplitudes.length} percent: $percent max: $maximum');
    return count > 0;
  }

  void addGuiding(String guidance) async {
    options.guidance.add(guidance);
  }

  void clearGuiding() async {
    options.guidance.clear();
  }

  _print(String text) {
    if (options.log) {
      print(text);
    }
  }

  Future<String> analyzeImage(File image) async {
    return '';
  }
}
