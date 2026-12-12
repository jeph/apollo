import 'package:apollo/home/domain/app_info.dart';
import 'package:material_ui/material_ui.dart';

class HomePage extends StatelessWidget {
  const new({required this.appInfo, super.key});

  final AppInfo appInfo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(appInfo.title)),
      body: Center(child: Text(appInfo.message)),
    );
  }
}
