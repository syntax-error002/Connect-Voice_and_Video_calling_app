// Automatic FlutterFlow imports
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import 'index.dart'; // Imports other custom widgets
import 'package:flutter/material.dart';
// Begin custom widget code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import 'dart:typed_data';
import 'package:agora_rtc_engine/rtc_local_view.dart' as RtcLocalView;
import 'package:agora_rtc_engine/rtc_remote_view.dart' as RtcRemoteView;
import 'package:agora_rtc_engine/rtc_engine.dart';
import 'dart:async';
import 'dart:convert';

// --- CHAT MESSAGE MODEL (Moved outside the widget state for clarity) ---

class ChatMessage {
  final String message;
  final String sender;
  final bool isFromMe;
  final bool isSystem;
  final DateTime timestamp;

  ChatMessage({
    required this.message,
    this.sender = '',
    this.isFromMe = false,
    this.isSystem = false,
    required this.timestamp,
  });
}

// --- VIDEO CHAT WIDGET ---

class VideoChatWidget extends StatefulWidget {
  const VideoChatWidget({
    Key? key,
    this.width,
    this.height,
    required this.channelName,
    required this.appId,
    required this.token,
    this.isTutor = false,
    this.tutorName = '',
    this.studentName = '',
    this.sessionDuration = 60,
  }) : super(key: key);

  final double? width;
  final double? height;
  final String channelName;
  final String appId;
  final String token;
  final bool isTutor;
  final String tutorName;
  final String studentName;
  final int sessionDuration;

  @override
  State<VideoChatWidget> createState() => _VideoChatWidgetState();
}

class _VideoChatWidgetState extends State<VideoChatWidget> {
  // UI State
  bool isCameraOff = false;
  bool isMuted = false;
  bool showChat = false;
  bool _showControls = true;
  int _unreadCount = 0;

  // Agora State
  RtcEngine? _engine;
  bool _localUserJoined = false;
  int? _remoteUid;
  bool _isSwapped = false;
  int? _streamId;

  // Timers & Data
  Timer? _controlsTimer;
  Timer? _sessionTimer;
  int _remainingMinutes = 0;

  List<ChatMessage> _chatMessages = [];
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  static const String _chatMessageType = 'chat_message';

  @override
  void initState() {
    super.initState();
    _remainingMinutes = widget.sessionDuration;
    initializeAgora();
    _startSessionTimer();
    _startControlsTimer();
  }

  // --- TIMER & CONTROL LOGIC ---

  void _startControlsTimer() {
    _controlsTimer?.cancel();
    _controlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _remoteUid != null) {
        setState(() => _showControls = false);
      }
    });
  }

  void _onScreenTap() {
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _startControlsTimer();
    } else {
      _controlsTimer?.cancel();
    }
  }

  void _startSessionTimer() {
    _sessionTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (mounted) {
        setState(() {
          _remainingMinutes--;
          if (_remainingMinutes <= 0) {
            _endSession();
          }
        });
      }
    });
  }

  // Use Navigator.pop to exit the widget/screen.
  void _endSession() {
    _sessionTimer?.cancel();
    _controlsTimer?.cancel();
    _engine?.leaveChannel();
    _engine?.destroy();

    // Ensure the pop happens on the next frame to avoid state errors
    Future.delayed(Duration.zero, () {
      if (mounted) {
        Navigator.of(context).pop({
          'sessionEnded': true,
          'duration': widget.sessionDuration - _remainingMinutes,
        });
      }
    });
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    _controlsTimer?.cancel();
    _chatController.dispose();
    _chatScrollController.dispose();
    // Engine cleanup is now mostly handled in _endSession,
    // but keep backups here in case user navigates away directly.
    _engine?.leaveChannel();
    _engine?.destroy();
    super.dispose();
  }

  // --- AGORA INITIALIZATION ---

  Future<void> initializeAgora() async {
    try {
      _engine = await RtcEngine.create(widget.appId);
      await _engine!.enableVideo();
      await _engine!.setVideoEncoderConfiguration(VideoEncoderConfiguration(
        dimensions: VideoDimensions(width: 640, height: 480),
      ));

      _engine!.setEventHandler(RtcEngineEventHandler(
          joinChannelSuccess: (String channel, int uid, int elapsed) {
        debugPrint('Local user joined channel: $channel, uid: $uid');
        setState(() => _localUserJoined = true);
        _createDataStream(); // Create stream only after joining
      }, userJoined: (int uid, int elapsed) {
        debugPrint('Remote user joined: $uid');
        setState(() => _remoteUid = uid);
        _addSystemMessage("${_getOtherUserName()} joined");
      }, userOffline: (int uid, UserOfflineReason reason) {
        debugPrint('Remote user offline: $uid, reason: $reason');
        setState(() {
          if (_remoteUid == uid) _remoteUid = null;
        });
        _addSystemMessage("${_getOtherUserName()} left");
      }, streamMessage: (int uid, int streamId, Uint8List data) {
        _handleChatMessage(data);
      }, error: (ErrorCode code) {
        debugPrint('Agora Error: $code');
        // Consider showing a user-friendly error dialog here
      }));

      // Use ChannelProfile.Communication for video calls
      await _engine!.setChannelProfile(ChannelProfile.Communication);

      // Enable all necessary settings before joining
      await _engine!.enableLocalAudio(true);
      await _engine!.enableLocalVideo(true);

      await _engine!.joinChannel(widget.token, widget.channelName, null, 0);
    } catch (e) {
      debugPrint('Error initializing Agora: $e');
      // If initialization fails, you might want to call Navigator.pop
      // with an error state or show a full-screen error widget.
    }
  }

  // --- CHAT/DATA STREAM LOGIC ---

  Future<void> _createDataStream() async {
    try {
      // Reliable=true, Ordered=true
      _streamId = await _engine!.createDataStream(true, true);
      debugPrint('Data stream created with ID: $_streamId');
    } catch (e) {
      debugPrint('Error creating data stream: $e');
    }
  }

  void _sendChatMessage(String message) {
    final trimmedMessage = message.trim();
    if (trimmedMessage.isEmpty) return;

    final senderName = _getCurrentUserName();

    // 1. Add to local chat
    setState(() {
      _chatMessages.add(ChatMessage(
        message: trimmedMessage,
        sender: senderName,
        isFromMe: true,
        timestamp: DateTime.now(),
      ));
    });
    _scrollToBottom();

    // 2. Send via Agora data stream
    _sendAgoraChatMessage(trimmedMessage, senderName);

    _chatController.clear();
  }

  void _sendAgoraChatMessage(String message, String senderName) {
    if (_streamId == null) {
      debugPrint('Error: Data stream not available. Message not sent.');
      _addSystemMessage('Chat not connected. Please wait or try again.');
      return;
    }

    final messageData = {
      'type': _chatMessageType,
      'message': message,
      'sender': senderName,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };

    try {
      final jsonString = json.encode(messageData);
      final dataBytes = Uint8List.fromList(utf8.encode(jsonString));

      // Ensure data stream ID is valid
      final result = _engine!.sendStreamMessage(_streamId!, dataBytes);
      if (result != 0) {
        debugPrint(
            'Failed to send message via Agora stream. Error code: $result');
        _addSystemMessage('Failed to send message.');
      }
    } catch (e) {
      debugPrint('Error sending message: $e');
    }
  }

  void _handleChatMessage(Uint8List data) {
    try {
      final dataString = utf8.decode(data);
      final messageData = json.decode(dataString);

      if (messageData['type'] == _chatMessageType) {
        setState(() {
          _chatMessages.add(ChatMessage(
            message: messageData['message'],
            sender: messageData['sender'],
            isFromMe: false,
            timestamp: DateTime.now(),
          ));
          if (!showChat) _unreadCount++;
        });
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('Error parsing received message: $e');
    }
  }

  void _addSystemMessage(String message) {
    setState(() {
      _chatMessages.add(ChatMessage(
        message: message,
        isSystem: true,
        timestamp: DateTime.now(),
      ));
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollController.hasClients) {
        _chatScrollController.animateTo(
          _chatScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // --- UTILS ---

  String _getOtherUserName() {
    return widget.isTutor ? widget.studentName : widget.tutorName;
  }

  String _getCurrentUserName() {
    return widget.isTutor ? widget.tutorName : widget.studentName;
  }

  void _swapVideos() {
    if (_remoteUid != null) {
      setState(() => _isSwapped = !_isSwapped);
    }
  }

  // --- VIDEO WIDGET BUILDERS ---

  Widget _localVideoFull() {
    if (!_localUserJoined) {
      return _buildLoadingView('Connecting...');
    }
    if (isCameraOff) {
      return _buildAvatarView(_getCurrentUserName(), 'Camera is off');
    }
    // Ensures the view is correctly loaded
    return const RtcLocalView.SurfaceView();
  }

  Widget _localVideoSmall() {
    if (!_localUserJoined) {
      return _buildSmallLoadingView();
    }
    if (isCameraOff) {
      return _buildSmallAvatar(_getCurrentUserName());
    }
    return const RtcLocalView.SurfaceView();
  }

  Widget _remoteVideoFull() {
    if (_remoteUid == null) {
      return _buildLoadingView('Waiting for ${_getOtherUserName()}...');
    }
    return RtcRemoteView.SurfaceView(
      uid: _remoteUid!,
      channelId: widget.channelName,
    );
  }

  Widget _remoteVideoSmall() {
    if (_remoteUid == null) {
      return _buildSmallPlaceholderView();
    }
    return RtcRemoteView.SurfaceView(
      uid: _remoteUid!,
      channelId: widget.channelName,
    );
  }

  Widget _buildSmallLoadingView() {
    return Container(
      color: Colors.black87,
      child: const Center(
        child: CircularProgressIndicator(color: Colors.blue, strokeWidth: 2),
      ),
    );
  }

  Widget _buildSmallPlaceholderView() {
    return Container(
      color: Colors.black87,
      child: const Center(
        child: Icon(Icons.person_outline, color: Colors.white38, size: 32),
      ),
    );
  }

  Widget _buildLoadingView(String text) {
    return Container(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Colors.blue),
            const SizedBox(height: 16),
            Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatarView(String name, String subtitle) {
    return Container(
      color: const Color(0xFF1A1A1A),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: const BoxDecoration(
                color: Colors.blue,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white54, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmallAvatar(String name) {
    return Container(
      color: Colors.black87,
      child: Center(
        child: Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            color: Colors.blue,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- MAIN BUILD METHOD ---

  @override
  Widget build(BuildContext context) {
    // This allows the full screen to be used
    final safeAreaTopPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: _onScreenTap,
        child: Stack(
          children: [
            // Main video area
            _buildVideoArea(safeAreaTopPadding),

            // Top bar
            if (_showControls) _buildTopBar(safeAreaTopPadding),

            // Bottom controls
            if (_showControls) _buildBottomControls(),

            // Chat panel
            if (showChat) _buildChatPanel(safeAreaTopPadding),

            // Time warning
            if (_remainingMinutes <= 5 && _remainingMinutes > 0)
              _buildTimeWarning(safeAreaTopPadding),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoArea(double safeAreaTopPadding) {
    return Stack(
      children: [
        // Full screen video (Main)
        Center(
          child: _isSwapped ? _remoteVideoFull() : _localVideoFull(),
        ),

        // Picture-in-picture (Small)
        Positioned(
          top: safeAreaTopPadding + 16, // Adjusted position
          right: 16,
          child: GestureDetector(
            onTap: _swapVideos,
            child: Container(
              width: 100,
              height: 140,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white30, width: 2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _isSwapped ? _localVideoSmall() : _remoteVideoSmall(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(double safeAreaTopPadding) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(16, safeAreaTopPadding + 8, 16, 12),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black54, Colors.transparent],
          ),
        ),
        child: Row(
          children: [
            // Avatar (for the other user)
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                  color: Colors.blue,
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: _remoteUid != null
                          ? Colors.greenAccent
                          : Colors.white24,
                      width: 2)),
              child: Center(
                child: Text(
                  _getOtherUserName().isNotEmpty
                      ? _getOtherUserName()[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Name and status
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _getOtherUserName(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _remoteUid != null ? 'Connected' : 'Waiting...',
                    style: TextStyle(
                      color: _remoteUid != null
                          ? Colors.greenAccent
                          : Colors.white70,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),

            // Timer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _remainingMinutes <= 5
                    ? Colors.red.withOpacity(0.8)
                    : Colors.black38,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.access_time,
                    color: Colors.white,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${_remainingMinutes}m',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControls() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, MediaQuery.of(context).padding.bottom + 16),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black54, Colors.transparent],
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildControlButton(
              icon: isCameraOff ? Icons.videocam_off : Icons.videocam,
              onPressed: () {
                setState(() {
                  isCameraOff = !isCameraOff;
                  _engine?.enableLocalVideo(!isCameraOff);
                });
                _startControlsTimer();
              },
              backgroundColor: isCameraOff ? Colors.red : Colors.white24,
            ),
            _buildControlButton(
              icon: isMuted ? Icons.mic_off : Icons.mic,
              onPressed: () {
                setState(() {
                  isMuted = !isMuted;
                  _engine?.muteLocalAudioStream(isMuted);
                });
                _startControlsTimer();
              },
              backgroundColor: isMuted ? Colors.red : Colors.white24,
            ),
            _buildControlButton(
              icon: Icons.flip_camera_android,
              onPressed: () {
                _engine?.switchCamera();
                _startControlsTimer();
              },
              backgroundColor: Colors.white24,
            ),
            Stack(
              clipBehavior: Clip.none,
              children: [
                _buildControlButton(
                  icon: Icons.chat_bubble,
                  onPressed: () {
                    setState(() {
                      showChat = !showChat;
                      if (showChat) _unreadCount = 0;
                    });
                    _startControlsTimer();
                  },
                  backgroundColor: showChat ? Colors.blue : Colors.white24,
                ),
                if (_unreadCount > 0 && !showChat)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 18,
                        minHeight: 18,
                      ),
                      child: Center(
                        child: Text(
                          _unreadCount > 9 ? '9+' : '$_unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            _buildControlButton(
              icon: Icons.call_end,
              onPressed: _endSession,
              backgroundColor: Colors.red,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required VoidCallback onPressed,
    required Color backgroundColor,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: backgroundColor,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
  }

  Widget _buildChatPanel(double safeAreaTopPadding) {
    // Clear unread count when chat opens
    if (_unreadCount > 0) {
      Future.delayed(Duration.zero, () {
        if (mounted) setState(() => _unreadCount = 0);
      });
    }

    return Positioned(
      right: 0,
      top: 0,
      bottom: 0,
      width: 300,
      child: Container(
        color: const Color(0xFF1E1E1E), // Dark background for chat
        child: Column(
          children: [
            // Header
            Container(
              padding: EdgeInsets.fromLTRB(16, safeAreaTopPadding + 10, 8, 10),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.chat_bubble, color: Colors.blue, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Messages',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => showChat = false),
                    icon:
                        const Icon(Icons.close, color: Colors.white, size: 20),
                  ),
                ],
              ),
            ),

            // Messages
            Expanded(
              child: _chatMessages.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 48,
                            color: Colors.white24,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Start the conversation!',
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      controller: _chatScrollController,
                      padding: const EdgeInsets.all(12),
                      itemCount: _chatMessages.length,
                      itemBuilder: (context, index) {
                        return _buildChatMessage(_chatMessages[index]);
                      },
                    ),
            ),

            // Input
            Container(
              padding: EdgeInsets.fromLTRB(
                  12, 12, 12, MediaQuery.of(context).padding.bottom + 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: TextField(
                        controller: _chatController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          hintText: 'Type a message...',
                          hintStyle: TextStyle(color: Colors.white54),
                          border: InputBorder.none,
                        ),
                        onSubmitted: _sendChatMessage,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      onPressed: () => _sendChatMessage(_chatController.text),
                      icon:
                          const Icon(Icons.send, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatMessage(ChatMessage message) {
    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white12,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              message.message,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment:
            message.isFromMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: message.isFromMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!message.isFromMe)
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 2),
                child: Text(
                  message.sender,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                  ),
                ),
              ),
            Container(
              constraints: const BoxConstraints(maxWidth: 220),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: message.isFromMe ? Colors.blue : Colors.white12,
                borderRadius: BorderRadius.circular(16).copyWith(
                  topRight: message.isFromMe
                      ? Radius.zero
                      : const Radius.circular(16),
                  topLeft: message.isFromMe
                      ? const Radius.circular(16)
                      : Radius.zero,
                ),
              ),
              child: Text(
                message.message,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeWarning(double safeAreaTopPadding) {
    return Positioned(
      top: safeAreaTopPadding + 70, // Below the top bar
      left: 16,
      right: 16,
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withOpacity(0.9),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.warning, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Text(
                'Session ending in $_remainingMinutes min',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
