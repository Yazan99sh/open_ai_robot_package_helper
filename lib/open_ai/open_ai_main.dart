import 'dart:convert';
import 'dart:io';
import 'package:openai_dart/openai_dart.dart';

class OpenAIMain {
  late OpenAIClient client;
  Future<void> initOpenAIClient(String appKey, String organizationId) async {
    client = OpenAIClient(apiKey: appKey, organization: organizationId);
  }

  Future<OpenAIChatCompleteResponse?> askAQuestionForTextAndAudio(String text,
      List<ChatCompletionMessage> messages) async {
    try {
      final result = await client.createChatCompletion(
        request: CreateChatCompletionRequest(
          n: 1,
          model: const ChatCompletionModel.model(
            ChatCompletionModels.gpt4oAudioPreview,
          ),
          modalities: [
            ChatCompletionModality.audio,
            ChatCompletionModality.text,
          ],
          audio: ChatCompletionAudioOptions(
            format: ChatCompletionAudioFormat.mp3,
            voice: ChatCompletionAudioVoice.alloy,
          ),
          messages: messages +
              [
                ChatCompletionMessage.user(
                  content: ChatCompletionUserMessageContent.parts([
                    ChatCompletionMessageContentPart.text(
                      text: text,
                    ),
                  ]),
                ),
              ],
        ),
      );
      return OpenAIChatCompleteResponse(
        text: result.choices.first.message.audio?.transcript ?? 'ooooooh',
        audioData: result.choices.first.message.audio?.data ?? '',
      );
    } catch (e) {
      print(e.toString());
      return null;
    }
  }

  Future<String?> translateAudioToText(String audioPath) async {
    try {
      var audioBytes = await File(audioPath).readAsBytes();
      String audioData = base64Encode(audioBytes);
      final result = await client.createChatCompletion(
        request: CreateChatCompletionRequest(
          n: 1,
          model: const ChatCompletionModel.model(
            ChatCompletionModels.gpt4oAudioPreview,
          ),
          modalities: [
            ChatCompletionModality.text,
            ChatCompletionModality.audio,
          ],
          audio: ChatCompletionAudioOptions(
            format: ChatCompletionAudioFormat.wav,
            voice: ChatCompletionAudioVoice.alloy,
          ),
          messages: [
            ChatCompletionMessage.user(
              content: ChatCompletionUserMessageContent.parts([
                const ChatCompletionMessageContentPart.text(
                  text:
                      'transcript the current recording in the same language that used in this record',
                ),
                ChatCompletionMessageContentPart.audio(
                  type: ChatCompletionMessageContentPartType.inputAudio,
                  inputAudio: ChatCompletionMessageInputAudio(
                    data: audioData,
                    format: ChatCompletionMessageInputAudioFormat.wav,
                  ),
                ),
              ]),
            ),
          ],
        ),
      );
      return result.choices.first.message.audio?.transcript ?? 'ooooooh';
    } catch (e) {
      print(e.toString());
      return null;
    }
  }

  Future<String> sendAQuestionToChatGpt(messages) async {
    final result = await client.createChatCompletion(
      request: CreateChatCompletionRequest(
        model: const ChatCompletionModel.model(
          ChatCompletionModels.gpt5,
        ),
        messages: messages,
      ),
    );
    return result.choices.first.message.content.toString();
  }

  Future<OpenAIChatCompleteResponse> generateSpeechAudio(String text) async {
    final result = await client.createChatCompletion(
      request: CreateChatCompletionRequest(
        model: const ChatCompletionModel.model(
          ChatCompletionModels.gpt4oAudioPreview,
        ),
        modalities: [
          ChatCompletionModality.audio,
          ChatCompletionModality.text,
        ],
        audio: ChatCompletionAudioOptions(
          format: ChatCompletionAudioFormat.wav,
          voice: ChatCompletionAudioVoice.alloy,
        ),
        messages: [
          ChatCompletionMessage.user(
            content: ChatCompletionUserMessageContent.parts([
              const ChatCompletionMessageContentPart.text(
                text:
                    'Generate a speech audio for the following text, the audio should be in the specific language of the text',
              ),
              ChatCompletionMessageContentPart.text(
                text: text,
              ),
            ]),
          ),
        ],
      ),
    );
    return OpenAIChatCompleteResponse(
      text: result.choices.first.message.content.toString(),
      audioData: result.choices.first.message.audio?.data ?? '',
    );
  }
}

class OpenAIChatCompleteResponse {
  String text;
  String? audioData;
  OpenAIChatCompleteResponse({required this.text, required this.audioData});
}
