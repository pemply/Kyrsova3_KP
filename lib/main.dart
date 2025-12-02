import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PhotoMemoriesApp());
}

// =====================================================
//  БАЗА ДАНИХ (SQLite)
// =====================================================

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  static const _dbName = 'photo_memories.db';
  static const _dbVersion = 1;

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, _dbName);

    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        email TEXT NOT NULL UNIQUE,
        password TEXT NOT NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE memories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        image_path TEXT NOT NULL,
        comment TEXT NOT NULL,
        date TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
      );
    ''');
  }
}

// =====================================================
//  МОДЕЛІ
// =====================================================

class AppUser {
  final int id;
  final String email;
  final String password;

  AppUser({
    required this.id,
    required this.email,
    required this.password,
  });

  factory AppUser.fromMap(Map<String, dynamic> map) => AppUser(
    id: map['id'] as int,
    email: map['email'] as String,
    password: map['password'] as String,
  );
}

class MemoryItem {
  final int id;
  final int userId;
  final String imagePath;
  final String comment;
  final DateTime date;

  MemoryItem({
    required this.id,
    required this.userId,
    required this.imagePath,
    required this.comment,
    required this.date,
  });

  factory MemoryItem.fromMap(Map<String, dynamic> map) => MemoryItem(
    id: map['id'] as int,
    userId: map['user_id'] as int,
    imagePath: map['image_path'] as String,
    comment: map['comment'] as String,
    date: DateTime.parse(map['date'] as String),
  );
}

// =====================================================
//  СЕРВІС АВТОРИЗАЦІЇ
// =====================================================

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final _dbProvider = AppDatabase.instance;
  AppUser? currentUser;

  bool get isLoggedIn => currentUser != null;

  Future<AppUser> register(String email, String password) async {
    final db = await _dbProvider.database;

    final existing = await db.query(
      'users',
      where: 'email = ?',
      whereArgs: [email],
    );
    if (existing.isNotEmpty) {
      throw Exception('Користувач з таким email вже існує');
    }

    final id = await db.insert('users', {
      'email': email,
      'password': password,
    });

    currentUser = AppUser(id: id, email: email, password: password);
    return currentUser!;
  }

  Future<AppUser> login(String email, String password) async {
    final db = await _dbProvider.database;

    final result = await db.query(
      'users',
      where: 'email = ? AND password = ?',
      whereArgs: [email, password],
    );

    if (result.isEmpty) {
      throw Exception('Невірний email або пароль');
    }

    currentUser = AppUser.fromMap(result.first);
    return currentUser!;
  }

  Future<void> logout() async {
    currentUser = null;
  }

  Future<void> deleteAccount() async {
    final user = currentUser;
    if (user == null) return;

    final db = await _dbProvider.database;

    await db.delete(
      'memories',
      where: 'user_id = ?',
      whereArgs: [user.id],
    );
    await db.delete(
      'users',
      where: 'id = ?',
      whereArgs: [user.id],
    );

    currentUser = null;
  }
}

// =====================================================
//  СЕРВІС СПОГАДІВ
// =====================================================

class MemoryService {
  MemoryService._();
  static final MemoryService instance = MemoryService._();

  final _dbProvider = AppDatabase.instance;
  final _auth = AuthService.instance;

  Future<void> createMemory({
    required String imagePath,
    required String comment,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('Користувач не авторизований');
    }

    final db = await _dbProvider.database;
    await db.insert('memories', {
      'user_id': user.id,
      'image_path': imagePath,
      'comment': comment,
      'date': DateTime.now().toIso8601String(),
    });
  }

  Future<List<MemoryItem>> getMemories({String? search}) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('Користувач не авторизований');
    }

    final db = await _dbProvider.database;
    List<Map<String, dynamic>> rows;

    if (search == null || search.isEmpty) {
      rows = await db.query(
        'memories',
        where: 'user_id = ?',
        whereArgs: [user.id],
        orderBy: 'date DESC',
      );
    } else {
      rows = await db.query(
        'memories',
        where: 'user_id = ? AND comment LIKE ?',
        whereArgs: [user.id, '%$search%'],
        orderBy: 'date DESC',
      );
    }

    return rows.map((e) => MemoryItem.fromMap(e)).toList();
  }

  Future<void> deleteMemory(int id) async {
    final db = await _dbProvider.database;
    await db.delete(
      'memories',
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

// =====================================================
//  ГОЛОВНИЙ APP
// =====================================================

class PhotoMemoriesApp extends StatelessWidget {
  const PhotoMemoriesApp({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthService.instance;

    return MaterialApp(
      title: 'Фото-спогади',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      initialRoute:
      auth.isLoggedIn ? HomeScreen.routeName : LoginScreen.routeName,
      routes: {
        LoginScreen.routeName: (ctx) => const LoginScreen(),
        HomeScreen.routeName: (ctx) => const HomeScreen(),
      },
    );
  }
}

// =====================================================
//  ЕКРАН ЛОГІНУ
// =====================================================

class LoginScreen extends StatefulWidget {
  static const routeName = '/login';

  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AuthService.instance;
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _loading = false;
  String? _error;

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _auth.login(
        _emailController.text.trim(),
        _passwordController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(HomeScreen.routeName);
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _goToRegister() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const RegisterScreen()),
    );
  }

  void _goToDeleteAccount() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const DeleteAccountScreen()),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Авторизація')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                const Text(
                  'Увійдіть у свій акаунт',
                  style: TextStyle(fontSize: 20),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                  value == null || value.isEmpty ? 'Введіть email' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Пароль',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.length < 4
                      ? 'Мінімум 4 символи'
                      : null,
                ),
                const SizedBox(height: 12),
                if (_error != null)
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _loading ? null : _login,
                  child: _loading
                      ? const CircularProgressIndicator()
                      : const Text('Увійти'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _goToRegister,
                  child: const Text('Зареєструватися'),
                ),
                TextButton(
                  onPressed: _goToDeleteAccount,
                  child: const Text('Видалити обліковий запис'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================
//  ЕКРАН РЕЄСТРАЦІЇ
// =====================================================

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _auth = AuthService.instance;
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _loading = false;
  String? _error;

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _auth.register(
        _emailController.text.trim(),
        _passwordController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(HomeScreen.routeName);
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Реєстрація')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                const Text(
                  'Створіть новий акаунт',
                  style: TextStyle(fontSize: 20),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                  value == null || value.isEmpty ? 'Введіть email' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Пароль',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.length < 4
                      ? 'Мінімум 4 символи'
                      : null,
                ),
                const SizedBox(height: 12),
                if (_error != null)
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _loading ? null : _register,
                  child: _loading
                      ? const CircularProgressIndicator()
                      : const Text('Зареєструватися'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================
//  ЕКРАН ВИДАЛЕННЯ АККАУНТА
// =====================================================

class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _auth = AuthService.instance;

  bool _loading = false;
  String? _error;

  Future<void> _deleteAccount() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _auth.deleteAccount();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
            (route) => false,
      );
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoggedIn = _auth.isLoggedIn;

    return Scaffold(
      appBar: AppBar(title: const Text('Видалення облікового запису')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Text(
              'УВАГА! Це безповоротна операція. '
                  'Будуть видалені ваш акаунт і всі фото-спогади.',
            ),
            const SizedBox(height: 16),
            if (!isLoggedIn)
              const Text(
                'Спочатку увійдіть у акаунт, щоб його видалити.',
                style: TextStyle(color: Colors.red),
              ),
            if (_error != null)
              Text(
                _error!,
                style: const TextStyle(color: Colors.red),
              ),
            const Spacer(),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
              ),
              onPressed: (!isLoggedIn || _loading) ? null : _deleteAccount,
              child: _loading
                  ? const CircularProgressIndicator()
                  : const Text('Видалити акаунт назавжди'),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
//  HOME SCREEN
// =====================================================

class HomeScreen extends StatefulWidget {
  static const routeName = '/home';

  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _auth = AuthService.instance;
  final _memories = MemoryService.instance;
  final _searchController = TextEditingController();

  List<MemoryItem> _items = [];
  bool _loading = true;
  String? _error;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      _search = _searchController.text.trim();
      _loadMemories();
    });
    _loadMemories();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMemories() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final list = await _memories.getMemories(
        search: _search.isEmpty ? null : _search,
      );
      setState(() {
        _items = list;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    await _auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
    );
  }

  void _goToCreateMemory() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const CreateMemoryScreen()))
        .then((_) => _loadMemories());
  }

  Future<void> _deleteMemory(int id) async {
    await _memories.deleteMemory(id);
    _loadMemories();
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Фото-спогади'),
        actions: [
          IconButton(
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Column(
        children: [
          if (user != null)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text('Ви увійшли як: ${user.email}'),
            ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Пошук по коментарях',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text('Помилка: $_error'))
                : _items.isEmpty
                ? const Center(
              child: Text('Ще немає фото-спогадів'),
            )
                : ListView.builder(
              itemCount: _items.length,
              itemBuilder: (context, index) {
                final m = _items[index];
                return MemoryTile(
                  memory: m,
                  onDelete: () => _deleteMemory(m.id),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _goToCreateMemory,
        child: const Icon(Icons.add_a_photo),
      ),
    );
  }
}

// =====================================================
//  CREATE MEMORY SCREEN
// =====================================================

class CreateMemoryScreen extends StatefulWidget {
  const CreateMemoryScreen({super.key});

  @override
  State<CreateMemoryScreen> createState() => _CreateMemoryScreenState();
}

class _CreateMemoryScreenState extends State<CreateMemoryScreen> {
  final _memories = MemoryService.instance;
  final _commentController = TextEditingController();

  File? _imageFile;
  bool _loading = false;
  String? _error;

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final XFile? picked =
    await picker.pickImage(source: ImageSource.camera, imageQuality: 80);
    if (picked != null) {
      setState(() {
        _imageFile = File(picked.path);
      });
    }
  }

  Future<void> _saveMemory() async {
    if (_imageFile == null) {
      setState(() {
        _error = 'Спочатку зробіть фото';
      });
      return;
    }
    if (_commentController.text.trim().isEmpty) {
      setState(() {
        _error = 'Введіть коментар';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _memories.createMemory(
        imagePath: _imageFile!.path,
        comment: _commentController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новий спогад')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (_imageFile != null)
              Image.file(_imageFile!, height: 250, fit: BoxFit.cover)
            else
              Container(
                height: 250,
                width: double.infinity,
                color: Colors.grey.shade300,
                child: const Center(child: Text('Немає фото')),
              ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _pickImage,
              icon: const Icon(Icons.camera_alt),
              label: const Text('Зробити фото'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _commentController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Коментар',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Text(
                _error!,
                style: const TextStyle(color: Colors.red),
              ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _loading ? null : _saveMemory,
              child: _loading
                  ? const CircularProgressIndicator()
                  : const Text('Зберегти спогад'),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
//  FULLSCREEN IMAGE SCREEN
// =====================================================

class FullscreenImageScreen extends StatelessWidget {
  final String imagePath;

  const FullscreenImageScreen({super.key, required this.imagePath});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => Navigator.of(context).pop(),
        child: Center(
          child: Hero(
            tag: imagePath,
            child: Image.file(
              File(imagePath),
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================
//  TILE ДЛЯ СПИСКУ СПОГАДІВ
// =====================================================

class MemoryTile extends StatelessWidget {
  final MemoryItem memory;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const MemoryTile({
    super.key,
    required this.memory,
    this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final file = File(memory.imagePath);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      child: ListTile(
        onTap: () {
          // свій callback якщо треба
          if (onTap != null) onTap!();

          // відкриття фото на повний екран
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => FullscreenImageScreen(
                imagePath: memory.imagePath,
              ),
            ),
          );
        },
        leading: file.existsSync()
            ? Hero(
          tag: memory.imagePath,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(
              file,
              width: 60,
              height: 60,
              fit: BoxFit.cover,
            ),
          ),
        )
            : const Icon(Icons.image_not_supported),
        title: Text(memory.comment),
        subtitle: Text(
          memory.date.toLocal().toString().split('.').first,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: onDelete != null
            ? IconButton(
          icon: const Icon(Icons.delete),
          onPressed: onDelete,
        )
            : null,
      ),
    );
  }
}
