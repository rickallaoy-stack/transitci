import 'package:shared_preferences/shared_preferences.dart';

class AssistantSettings {
  const AssistantSettings({
    this.model = 'gemini-flash-latest',
    this.temperature = 0.4,
    this.maxOutputTokens = 512,
    this.preferredTransport = 'SOTRA',
    this.responseStyle = 'Concise',
  });

  final String model;
  final double temperature;
  final int maxOutputTokens;
  final String preferredTransport;
  final String responseStyle;
}

class AssistantSettingsService {
  static const _modelKey = 'assistant_model';
  static const _temperatureKey = 'assistant_temperature';
  static const _tokensKey = 'assistant_max_output_tokens';
  static const _transportKey = 'assistant_preferred_transport';
  static const _styleKey = 'assistant_response_style';

  static Future<AssistantSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AssistantSettings(
      model: prefs.getString(_modelKey) ?? 'gemini-flash-latest',
      temperature: prefs.getDouble(_temperatureKey) ?? 0.4,
      maxOutputTokens: prefs.getInt(_tokensKey) ?? 512,
      preferredTransport: prefs.getString(_transportKey) ?? 'SOTRA',
      responseStyle: prefs.getString(_styleKey) ?? 'Concise',
    );
  }

  static Future<void> save(AssistantSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modelKey, settings.model.trim());
    await prefs.setDouble(_temperatureKey, settings.temperature);
    await prefs.setInt(_tokensKey, settings.maxOutputTokens);
    await prefs.setString(_transportKey, settings.preferredTransport);
    await prefs.setString(_styleKey, settings.responseStyle);
  }
}
