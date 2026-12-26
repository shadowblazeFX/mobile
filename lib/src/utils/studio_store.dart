import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class StudioStore {
  StudioStore._();

  static const String _kBlunders = 'studio_blunder_notes_v1';
  static const String _kMasteredDrills = 'studio_mastered_drills_v1';
  static const String _kSavedVideos = 'studio_saved_videos_v1';
  static const String _kRepertoire = 'studio_repertoire_lines_v1';
  static const String _kBestCoord = 'studio_coord_best_v1';
  static const String _kCheckedPatterns = 'studio_checked_patterns_v1';

  static Future<List<String>> getMasteredDrills() async {
    final p = await SharedPreferences.getInstance();
    return p.getStringList(_kMasteredDrills) ?? <String>[];
  }

  static Future<void> markDrillMastered(String id) async {
    final p = await SharedPreferences.getInstance();
    final list = (p.getStringList(_kMasteredDrills) ?? <String>[]).toSet()..add(id);
    await p.setStringList(_kMasteredDrills, list.toList());
  }

  static Future<List<String>> getSavedVideos() async {
    final p = await SharedPreferences.getInstance();
    return p.getStringList(_kSavedVideos) ?? <String>[];
  }

  static Future<List<String>> toggleSavedVideo(String id) async {
    final p = await SharedPreferences.getInstance();
    final set = (p.getStringList(_kSavedVideos) ?? <String>[]).toSet();
    if (!set.add(id)) set.remove(id);
    final next = set.toList();
    await p.setStringList(_kSavedVideos, next);
    return next;
  }

  static Future<List<Map<String, dynamic>>> getBlunderNotes() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kBlunders);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> addBlunderNote(Map<String, dynamic> note) async {
    final list = await getBlunderNotes();
    list.insert(0, note);
    final p = await SharedPreferences.getInstance();
    await p.setString(_kBlunders, jsonEncode(list));
  }

  static Future<void> saveBlunderNotes(List<Map<String, dynamic>> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kBlunders, jsonEncode(list));
  }

  static Future<List<Map<String, dynamic>>> getRepertoireLines() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kRepertoire);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> saveRepertoireLines(List<Map<String, dynamic>> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kRepertoire, jsonEncode(list));
  }

  static Future<int> getBestCoordScore() async {
    final p = await SharedPreferences.getInstance();
    return p.getInt(_kBestCoord) ?? 0;
  }

  static Future<void> setBestCoordScore(int score) async {
    final p = await SharedPreferences.getInstance();
    final current = p.getInt(_kBestCoord) ?? 0;
    if (score > current) await p.setInt(_kBestCoord, score);
  }

  static Future<List<String>> getCheckedPatterns() async {
    final p = await SharedPreferences.getInstance();
    return p.getStringList(_kCheckedPatterns) ?? <String>[];
  }

  static Future<void> setCheckedPatterns(List<String> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kCheckedPatterns, list);
  }
}
