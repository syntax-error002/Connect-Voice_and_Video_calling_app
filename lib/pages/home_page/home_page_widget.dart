import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/widgets/index.dart' as custom_widgets;
import 'package:flutter/material.dart';
import 'home_page_model.dart';
export 'home_page_model.dart';

class HomePageWidget extends StatefulWidget {
  const HomePageWidget({super.key});

  static String routeName = 'HomePage';
  static String routePath = '/homePage';

  @override
  State<HomePageWidget> createState() => _HomePageWidgetState();
}

class _HomePageWidgetState extends State<HomePageWidget> {
  late HomePageModel _model;

  final scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => HomePageModel());
  }

  @override
  void dispose() {
    _model.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        key: scaffoldKey,
        backgroundColor: FlutterFlowTheme.of(context).primaryBackground,
        body: SafeArea(
          top: true,
          child: Column(
            mainAxisSize: MainAxisSize.max,
            children: [
              Container(
                width: MediaQuery.sizeOf(context).width * 1.0,
                height: MediaQuery.sizeOf(context).height * 0.9,
                child: custom_widgets.VideoChatWidget(
                  width: MediaQuery.sizeOf(context).width * 1.0,
                  height: MediaQuery.sizeOf(context).height * 0.9,
                  channelName: 'reachSession',
                  appId: 'a8527dcfb5764e8298a7bebf4331350d',
                  token:
                      '007eJxTYCiqXzujzXlZq49o2bTNFZvr4iO8bO0W1m+fp7FAyXp/8yUFhkQLUyPzlOS0JFNzM5NUCyNLi0TzpNSkNBNjY0NjU4OU7j+smQ2BjAxBRqaMjAwQCOLzMBSlJiZnBKcWF2fm5zEwAAActiFy',
                  isTutor: true,
                  tutorName: 'Shaswat',
                  studentName: 'Stud1',
                  sessionDuration: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
