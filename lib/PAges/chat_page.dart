import 'dart:convert';
import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:flutter/material.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../consts.dart'; // GEMINI_API_KEY, NEWS_API_KEY

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ChatUser _currentUser = ChatUser(id: '1', firstName: "You");
  final ChatUser _geminiUser = ChatUser(id: '2', firstName: "Gemini");

  final List<ChatMessage> _messages = [];
  final List<ChatUser> _typingUsers = [];

  late final GenerativeModel _model;
  late ChatSession _chatSession;

  @override
  void initState() {
    super.initState();
    _model = GenerativeModel(model: 'gemini-2.5-flash', apiKey: GEMINI_API_KEY);
    _chatSession = _model.startChat();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        backgroundColor: Colors.deepPurple,
        title: const Text(
          "AI CHATBOT 2025",
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: _clearChat,
            icon: const Icon(Icons.delete_outline),
            tooltip: "Clear Chat",
          ),
        ],
      ),
      body: DashChat(
        currentUser: _currentUser,
        typingUsers: _typingUsers,
        messages: _messages,
        onSend: _sendMessage,
        messageOptions: MessageOptions(
          currentUserContainerColor: Colors.deepPurple,
          currentUserTextColor: Colors.white,
          containerColor: Colors.white,
          textColor: Colors.black87,
        ),
        inputOptions: InputOptions(
          inputDecoration: InputDecoration(
            hintText: "Type a message...",
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(30),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }

  void _sendMessage(ChatMessage chatMessage) {
    setState(() {
      _messages.insert(0, chatMessage);
      _typingUsers.add(_geminiUser);
    });

    _getLiveResponse(chatMessage.text);
  }

  Future<void> _getLiveResponse(String userQuestion) async {
    try {
      // 1️⃣ Fetch live Wikipedia & news data in parallel
      final results = await Future.wait([
        _fetchWikipediaSummary(userQuestion),
        _fetchNews(userQuestion),
      ]);

      final wikiSummary = results[0];
      final newsSummary = results[1];

      // 2️⃣ Prepare current date
      final now = DateTime.now();
      final formattedDate = DateFormat('EEEE, MMMM d, yyyy').format(now);

      // 3️⃣ Full prompt
      final prompt = """
You are an AI assistant aware of live 2025 data.
Current Date: $formattedDate

Wikipedia info: $wikiSummary
Recent News (Last 7 days): $newsSummary

Answer the user's question concisely and accurately.

User question: $userQuestion
""";

      // 4️⃣ Send to Gemini with retry in case of overload
      final answer = await _sendToGemini(prompt);

      setState(() {
        _messages.insert(
          0,
          ChatMessage(
            user: _geminiUser,
            createdAt: DateTime.now(),
            text: answer,
          ),
        );
      });
    } catch (e) {
      setState(() {
        _messages.insert(
          0,
          ChatMessage(
            user: _geminiUser,
            createdAt: DateTime.now(),
            text: "Error fetching live data: $e",
          ),
        );
      });
    } finally {
      setState(() {
        _typingUsers.remove(_geminiUser);
      });
    }
  }

  // Retry logic for model overload
  Future<String> _sendToGemini(String prompt) async {
    int retries = 3;
    while (retries > 0) {
      try {
        final content = Content.text(prompt);
        final response = await _chatSession.sendMessage(content);
        return response.text ?? "Sorry, no answer.";
      } catch (e) {
        if (e.toString().contains("overload")) {
          await Future.delayed(const Duration(seconds: 5));
          retries--;
        } else {
          return "Error: $e";
        }
      }
    }
    return "Gemini is currently overloaded. Please try again later.";
  }

  Future<String> _fetchWikipediaSummary(String query) async {
    try {
      String cleanQuery = query.trim().split(' ').take(3).join(' ');
      final url = Uri.parse(
          "https://en.wikipedia.org/api/rest_v1/page/summary/${Uri.encodeComponent(cleanQuery)}");
      final response = await http.get(url).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        String extract = data['extract'] ?? "";
        if (extract.length > 500) extract = '${extract.substring(0, 500)}...';
        return extract;
      }
      return "";
    } catch (_) {
      return "";
    }
  }

  Future<String> _fetchNews(String query) async {
    try {
      final now = DateTime.now();
      final weekAgo = now.subtract(const Duration(days: 7));
      final fromDate = DateFormat('yyyy-MM-dd').format(weekAgo);

      final url = Uri.parse(
          "https://newsapi.org/v2/everything?q=${Uri.encodeComponent(query)}&from=$fromDate&language=en&sortBy=publishedAt&pageSize=3&apiKey=$NEWS_API_KEY");

      final response = await http.get(url).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final articles = data['articles'] as List<dynamic>;
        List<String> newsItems = [];
        for (var i = 0; i < articles.length && i < 3; i++) {
          final article = articles[i];
          final title = article['title'] ?? '';
          final publishedAt = article['publishedAt'] ?? '';
          if (title.isNotEmpty) {
            if (publishedAt.isNotEmpty) {
              try {
                final date = DateTime.parse(publishedAt);
                final formatted = DateFormat('MMM d').format(date);
                newsItems.add("[$formatted] $title");
              } catch (_) {
                newsItems.add(title);
              }
            } else {
              newsItems.add(title);
            }
          }
        }
        return newsItems.join(" | ");
      }
      return "";
    } catch (_) {
      return "";
    }
  }

  void _clearChat() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Clear Chat"),
        content: const Text("Are you sure you want to clear all messages?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          TextButton(
            onPressed: () {
              setState(() {
                _messages.clear();
                _chatSession = _model.startChat();
              });
              Navigator.pop(context);
            },
            child: const Text("Clear"),
          ),
        ],
      ),
    );
  }
}
