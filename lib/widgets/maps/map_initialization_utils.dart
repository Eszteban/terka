import 'package:http/http.dart' as http;

Future<bool> canLoadMapTiles() async {
  try {
    final response = await http
        .get(Uri.parse('https://a.basemaps.cartocdn.com/dark_all/0/0/0.png?key=cb1_2gmz_1_b996c75a65c7686960df65a8'))
        .timeout(const Duration(seconds: 6));
    return response.statusCode == 200;
  } catch (_) {
    return false;
  }
}
