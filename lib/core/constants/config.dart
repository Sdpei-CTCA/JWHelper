import 'package:JWHelper/core/constants/campus_config.dart';

class Config {
  static String get baseUrl => CampusConfig.jwBaseUrl;
  static String get loginUrl => "$baseUrl/LoginHandler.ashx";
  static String get mainUrl => "$baseUrl/Navigation/main.aspx";
  static String get menuHandlerUrl => "$baseUrl/IndexMenuHandler.ashx";
  static String get gradesUrl => "$baseUrl/Student/MyMark.aspx";
  static String get timetableAPI => "$baseUrl/Teacher/TimeTableHandler.ashx";
  static String get progressUrl => "$baseUrl/Student/MyProgramProgress.aspx";
  static String get evaluationUrl =>
      "$baseUrl/Student/TeachingEvaluation/TeachingEvaluation.aspx";
  static String get evaluationHandler =>
      "$baseUrl/Student/TeachingEvaluation/EvaluationAnswerHandler.ashx";

  static const String userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
      "AppleWebKit/537.36 (KHTML, like Gecko) "
      "Chrome/91.0.4472.124 Safari/537.36";
}
