library open_ai_robot_helper;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:audio_session/audio_session.dart';
import 'package:audio_session/audio_session.dart' as ass;
import 'package:dart_openai/dart_openai.dart';
import 'package:open_ai_robot_helper/open_ai/open_ai_main.dart';
import 'package:open_ai_robot_helper/open_ai/option.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:openai_dart/openai_dart.dart' as o;

class OpenAiRobotHelper {
  late OpenAIMain openAIMain;
  late o.OpenAIClient client;
  late OpenAiOption options;
  List<OpenAIChatCompletionChoiceMessageModel> messages = [];
  late AudioRecorder record;
  late AudioPlayer player;

  Future<void> init(String appKey, String orgID, OpenAiOption opt) async {
    options = opt;
    openAIMain = OpenAIMain();
    await openAIMain.initOpenAIClient(appKey, orgID);
    client = o.OpenAIClient(apiKey: appKey);
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(
      avAudioSessionCategory: ass.AVAudioSessionCategory.playAndRecord,
      avAudioSessionCategoryOptions:
          AVAudioSessionCategoryOptions.allowBluetooth,
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
      avAudioSessionRouteSharingPolicy:
          AVAudioSessionRouteSharingPolicy.defaultPolicy,
      avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
      androidAudioAttributes: AndroidAudioAttributes(
        contentType: AndroidAudioContentType.speech,
        flags: AndroidAudioFlags.none,
        usage: AndroidAudioUsage.voiceCommunication,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
      androidWillPauseWhenDucked: true,
    ));
    player = AudioPlayer();
    record = AudioRecorder();
  }

  Timer? timer;
  DateTime startDuration = DateTime.now();
  StreamController<String> controller = StreamController<String>();
  StreamController<String> controllerForAudio = StreamController<String>();

  Stream<String> get getSpeechString => controller.stream;

  List<num> amplitudes = [];

  Future<void> startRecording() async {
    amplitudes = [];
    if (await record.hasPermission()) {
      startDuration = DateTime.now();
      final path = await getApplicationDocumentsDirectory();
      await Directory('${path.path}/recorder').create(recursive: true);

      // Check for available input devices
      final devices = await record.listInputDevices();
      InputDevice? selectedDevice;

      try {
        selectedDevice = devices.firstWhere(
          (device) =>
              device.label.toLowerCase().contains('bluetooth') ||
              device.label.toLowerCase().contains('headset') ||
              device.label.toLowerCase().contains('airpods') ||
              device.label.toLowerCase().contains('earbuds'),
        );
      } catch (e) {
        // No specific bluetooth device found, fallback to null (default)
        // or check if there is any device that is not built-in if desired
      }

      _print('Selected input device: ${selectedDevice?.label ?? "default"}');

      await record.start(
          RecordConfig(
            noiseSuppress: true,
            echoCancel: true,
            autoGain: true,
            device: selectedDevice,
          ),
          path: '${path.path}/recorder/speech.m4a');

      bool speechStarted = false;
      DateTime? lastSpeechTime;

      timer = Timer.periodic(const Duration(milliseconds: 25), (timer) async {
        Amplitude amplitude = await record.getAmplitude();
        amplitudes.add(amplitude.current);

        if (amplitude.current > options.silenceThreshold) {
          speechStarted = true;
          lastSpeechTime = DateTime.now();
        }

        bool timeoutReached =
            DateTime.now().difference(startDuration).inSeconds >
                options.maxRecordingDuration;
        bool silenceDetected = speechStarted &&
            lastSpeechTime != null &&
            DateTime.now().difference(lastSpeechTime!).inMilliseconds >
                options.silenceDuration;

        if (timeoutReached || silenceDetected) {
          await stopRecording();
          await _transcribe(path);
          await cleanRecording();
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

  void clearMemory() {
    messages.clear();
  }

  Future<String> sendANewMessage(String newMessage) async {
    if (messages.isEmpty) {
      if (options.character != Character.none) {
        messages.add(OpenAIChatCompletionChoiceMessageModel(
          content: [
            OpenAIChatCompletionChoiceMessageContentItemModel.text(
                options.character.characterPrompt),
          ],
          role: OpenAIChatMessageRole.system,
        ));
      }
      for (var g in options.guidance)
        messages.add(OpenAIChatCompletionChoiceMessageModel(
          content: [
            OpenAIChatCompletionChoiceMessageContentItemModel.text(g),
          ],
          role: OpenAIChatMessageRole.system,
        ));
    }
    messages.add(OpenAIChatCompletionChoiceMessageModel(
      content: [
        OpenAIChatCompletionChoiceMessageContentItemModel.text(newMessage),
      ],
      role: OpenAIChatMessageRole.user,
    ));
    final result = await openAIMain.sendAQuestionToChatGpt(messages,
        model: options.gptModel);
    messages.add(OpenAIChatCompletionChoiceMessageModel(
      content: [
        OpenAIChatCompletionChoiceMessageContentItemModel.text(result),
      ],
      role: OpenAIChatMessageRole.assistant,
    ));
    if (options.log) {
      for (var message in messages) {
        _print('role: ${message.role} content: ${message.content}');
      }
    }
    return result;
  }

  Future<void> getSpeechAudio(String text) async {
    final path = await openAIMain.generateSpeechAudio(text);
    await player.play(DeviceFileSource(path));
    await Future.delayed((await player.getDuration()) ??
        Duration(seconds: 1 * (text.length / 10).round()));
    return;
  }

  _transcribe(Directory path) async {
    if (_isSomeOneSpeaking() == false) {
      controller.add('');
      return;
    }
    try {
      final textResult = await openAIMain
          .convertAudioToText('${path.path}/recorder/speech.m4a');
      controller.add(textResult);
    } catch (e) {
      controller.add('');
    }
  }

  _isSomeOneSpeaking() {
    int count = 0;
    int maximum = -100;
    for (var i = 0; i < amplitudes.length - 1; i++) {
      _print('amplitude: ${amplitudes[i]} index : $i');
      if (amplitudes[i] > options.silenceThreshold) {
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
    if (messages.isNotEmpty) {
      messages.add(OpenAIChatCompletionChoiceMessageModel(
        content: [
          OpenAIChatCompletionChoiceMessageContentItemModel.text(guidance),
        ],
        role: OpenAIChatMessageRole.system,
      ));
    }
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
    final bytes = image.readAsBytesSync();
    final base64Image = base64Encode(bytes);
    final res = await client.createChatCompletion(
      request: o.CreateChatCompletionRequest(
        model: o.ChatCompletionModel.modelId(options.gptModel),
        messages: [
          o.ChatCompletionMessage.user(
            content: o.ChatCompletionUserMessageContent.parts([
              const o.ChatCompletionMessageContentPart.text(
                  text:
                      'Is this person wearing Hair Cover Musk and Hair Cover Cap ?, Please greet him if he wear both if he missing one name it and tell him that he can have one from the reception.'),
              o.ChatCompletionMessageContentPart.image(
                  imageUrl: o.ChatCompletionMessageImageUrl(
                      url: 'data:image/jpeg;base64,$base64Image')),
            ]),
          ),
        ],
        temperature: 0,
      ),
    );
    return res.choices.first.message.content.toString();
  }

  Future<String> sendTextToGpt(String text) async {
    if (messages.isEmpty) {
      if (options.character != Character.none) {
        messages.add(OpenAIChatCompletionChoiceMessageModel(
          content: [
            OpenAIChatCompletionChoiceMessageContentItemModel.text(
                options.character.characterPrompt),
          ],
          role: OpenAIChatMessageRole.system,
        ));
      }
      for (var g in options.guidance) {
        messages.add(OpenAIChatCompletionChoiceMessageModel(
          content: [
            OpenAIChatCompletionChoiceMessageContentItemModel.text(g),
          ],
          role: OpenAIChatMessageRole.system,
        ));
      }
    }
    messages.add(OpenAIChatCompletionChoiceMessageModel(
      content: [
        OpenAIChatCompletionChoiceMessageContentItemModel.text(text),
      ],
      role: OpenAIChatMessageRole.user,
    ));
    final result = await openAIMain.sendAQuestionToChatGpt(messages,
        model: options.gptModel);
    messages.add(OpenAIChatCompletionChoiceMessageModel(
      content: [
        OpenAIChatCompletionChoiceMessageContentItemModel.text(result),
      ],
      role: OpenAIChatMessageRole.assistant,
    ));
    if (options.log) {
      for (var message in messages) {
        _print('role: ${message.role} content: ${message.content}');
      }
    }
    return result;
  }
}
