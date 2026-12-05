import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const pkgs = <List<Object>>[
  ['20 جيجا', 300],
  ['25 جيجا', 350],
  ['30 جيجا', 400],
  ['35 جيجا', 450],
  ['40 جيجا', 480],
  ['50 جيجا', 500],
  ['60 جيجا', 550],
  ['70 جيجا', 600],
  ['80 جيجا', 650],
];
const days = [7, 11, 25];
const green = Color(0xFF2E9E50);

String norm(String s) {
  const a = '٠١٢٣٤٥٦٧٨٩';
  var r = s;
  for (var i = 0; i < 10; i++) {
    r = r.replaceAll(a[i], '$i');
  }
  return r.toLowerCase();
}

String fmt(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');

class Sub {
  String id, name, phone, pkg;
  int price, day;
  bool paid;
  Sub(this.id, this.name, this.phone, this.pkg, this.price, this.day,
      [this.paid = false]);
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'pkg': pkg,
        'price': price,
        'day': day,
        'paid': paid
      };
  factory Sub.fromJson(Map<String, dynamic> j) => Sub(j['id'], j['name'],
      j['phone'], j['pkg'], j['price'], j['day'], j['paid'] ?? false);
}

class _AuthClient extends http.BaseClient {
  final Map<String, String> _h;
  final http.Client _c = http.Client();
  _AuthClient(this._h);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_h);
    return _c.send(request);
  }
}

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'المفكره',
        theme: ThemeData(
          useMaterial3: true,
          colorSchemeSeed: const Color(0xFF3F51B5),
          scaffoldBackgroundColor: const Color(0xFFF3F5F9),
        ),
        builder: (c, w) =>
            Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  List<Sub> subs = [];
  bool loading = true;
  int day = 7;
  int addPkg = 0;
  final search = TextEditingController();
  final nameC = TextEditingController();
  final phoneC = TextEditingController();
  static const _fileName = 'almofakkera_backup.json';
  final GoogleSignIn _gs =
      GoogleSignIn(scopes: [drive.DriveApi.driveAppdataScope]);
  GoogleSignInAccount? user;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString('subs');
      if (s != null) {
        subs = (jsonDecode(s) as List)
            .map((e) => Sub.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {
      _msg('تعذر تحميل البيانات المحفوظة');
    }
    try {
      user = await _gs.signInSilently();
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  Future<String?> _findId(drive.DriveApi api) async {
    final r = await api.files.list(
        spaces: 'appDataFolder',
        q: "name='$_fileName'",
        $fields: 'files(id)');
    final f = r.files;
    return (f != null && f.isNotEmpty) ? f.first.id : null;
  }

  Future<bool> _backup({bool quiet = false}) async {
    final u = user;
    if (u == null) return false;
    try {
      final api = drive.DriveApi(_AuthClient(await u.authHeaders));
      final bytes = utf8.encode(
          jsonEncode({'v': 1, 'subs': subs.map((e) => e.toJson()).toList()}));
      final media = drive.Media(Stream.value(bytes), bytes.length);
      final id = await _findId(api);
      if (id == null) {
        await api.files.create(
            drive.File()
              ..name = _fileName
              ..parents = ['appDataFolder'],
            uploadMedia: media);
      } else {
        await api.files.update(drive.File(), id, uploadMedia: media);
      }
      if (!quiet) _msg('تم حفظ النسخة الاحتياطية');
      return true;
    } catch (_) {
      if (!quiet) _msg('تعذر النسخ الاحتياطي، تأكد من الإنترنت وإعدادات جوجل');
      return false;
    }
  }

  // -1 لا توجد نسخة، -2 خطأ، وإلا عدد المشتركين المسترجعين
  Future<int> _restore() async {
    final u = user;
    if (u == null) return -2;
    try {
      final api = drive.DriveApi(_AuthClient(await u.authHeaders));
      final id = await _findId(api);
      if (id == null) return -1;
      final m = await api.files.get(id,
          downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
      final data = await m.stream.expand((x) => x).toList();
      final j = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      final l = (j['subs'] as List)
          .map((e) => Sub.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (!mounted) return -2;
      setState(() => subs = l);
      await _save();
      return l.length;
    } catch (_) {
      return -2;
    }
  }

  Future<void> _signIn() async {
    try {
      final u = await _gs.signIn();
      if (u == null) return;
      setState(() => user = u);
      if (subs.isEmpty) {
        final n = await _restore();
        if (n > 0) {
          _msg('تم استرجاع $n مشترك من النسخة الاحتياطية');
        } else {
          _msg('تم تسجيل الدخول');
        }
      } else {
        final ok = await _backup(quiet: true);
        _msg(ok ? 'تم تسجيل الدخول وحفظ نسخة احتياطية' : 'تم تسجيل الدخول');
      }
    } catch (e) {
      _showSignInError(e);
    }
  }

  void _showSignInError(Object e) {
    final t = e.toString();
    String why;
    if (t.contains('ApiException: 10') || t.contains(': 10:')) {
      why = 'بصمة SHA-1 أو اسم الحزمة غير مطابقين لما في Google Cloud';
    } else if (t.contains('12500')) {
      why = 'إعداد شاشة الموافقة أو إضافة بريدك في Test users';
    } else if (t.contains('12501') || t.contains('canceled')) {
      why = 'تم إلغاء تسجيل الدخول';
    } else if (t.contains('ApiException: 7') || t.contains('network')) {
      why = 'لا يوجد اتصال بالإنترنت';
    } else if (t.contains('ApiException: 8') || t.contains('12502')) {
      why = 'خطأ مؤقت من خدمات جوجل، أعد المحاولة';
    } else {
      why = 'خطأ غير معروف';
    }
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعذر تسجيل الدخول'),
        content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(why),
                const SizedBox(height: 10),
                SelectableText(t,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 11, color: Colors.black54)),
              ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('حسنًا')),
        ],
      ),
    );
  }

  Future<void> _signOut() async {
    try {
      await _gs.signOut();
    } catch (_) {}
    if (mounted) setState(() => user = null);
    _msg('تم تسجيل الخروج');
  }

  void _confirmRestore() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('استعادة النسخة الاحتياطية'),
        content: const Text('سيتم استبدال البيانات الحالية بالنسخة المحفوظة.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final n = await _restore();
              if (n >= 0) {
                _msg('تم استرجاع $n مشترك');
              } else if (n == -1) {
                _msg('لا توجد نسخة احتياطية');
              } else {
                _msg('تعذر الاستعادة، تأكد من الإنترنت');
              }
            },
            child: const Text('استعادة'),
          ),
        ],
      ),
    );
  }

  void _cloudSheet() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('النسخ الاحتياطي',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (user == null) ...[
            const Text('سجّل الدخول بحساب جوجل لحفظ بياناتك واسترجاعها.',
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _signIn();
              },
              icon: const Icon(Icons.login),
              label: const Text('تسجيل الدخول بحساب جوجل'),
            ),
          ] else ...[
            Text(user!.email,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: Colors.black54)),
            const SizedBox(height: 4),
            const Text('يُحفظ تلقائيًا بعد كل تعديل.',
                style: TextStyle(fontSize: 12, color: Colors.black45)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _backup();
                },
                icon: const Icon(Icons.cloud_upload),
                label: const Text('نسخ احتياطي الآن'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _confirmRestore();
                },
                icon: const Icon(Icons.cloud_download),
                label: const Text('استعادة من النسخة الاحتياطية'),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _signOut();
              },
              child: const Text('تسجيل الخروج'),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _cloudBtn() => IconButton(
        tooltip: 'النسخ الاحتياطي',
        onPressed: _cloudSheet,
        icon: Icon(user == null ? Icons.cloud_off_outlined : Icons.cloud_done,
            color: user == null ? Colors.black45 : green),
      );

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('subs', jsonEncode(subs.map((e) => e.toJson()).toList()));
    } catch (_) {
      _msg('تعذر حفظ البيانات');
    }
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  final List<String> _undoS = [];
  final List<String> _redoS = [];

  String _snap() => jsonEncode(subs.map((e) => e.toJson()).toList());

  void _scheduleBackup() {
    _timer?.cancel();
    if (user != null) {
      _timer = Timer(const Duration(seconds: 3), () => _backup(quiet: true));
    }
  }

  void _change(VoidCallback f) {
    _undoS.add(_snap());
    if (_undoS.length > 50) _undoS.removeAt(0);
    _redoS.clear();
    setState(f);
    _save();
    _scheduleBackup();
  }

  void _apply(String snap) {
    final l = (jsonDecode(snap) as List)
        .map((e) => Sub.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    setState(() {
      subs = l;
    });
    _save();
    _scheduleBackup();
  }

  void _undo() {
    if (_undoS.isEmpty) return;
    _redoS.add(_snap());
    _apply(_undoS.removeLast());
    _msg('تم التراجع');
  }

  void _redo() {
    if (_redoS.isEmpty) return;
    _undoS.add(_snap());
    _apply(_redoS.removeLast());
    _msg('تمت الإعادة');
  }

  Widget _hbtn(IconData i, bool on, VoidCallback f, String tip) => IconButton(
        icon: Icon(i, size: 19),
        tooltip: tip,
        color: Theme.of(context).colorScheme.primary,
        disabledColor: Colors.black26,
        onPressed: on ? f : null,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 30, minHeight: 34),
        visualDensity: VisualDensity.compact,
      );

  int _total(Iterable<Sub> l) =>
      l.where((s) => !s.paid).fold(0, (a, s) => a + s.price);

  void _delete(Sub s) {
    _change(() => subs.removeWhere((e) => e.id == s.id));
  }

  void _add() {
    final n = nameC.text.trim(), ph = phoneC.text.trim();
    if (n.isEmpty) return _msg('اكتب الاسم');
    if (ph.length < 3) return _msg('اكتب رقم التلفون');
    final p = pkgs[addPkg];
    _change(() {
      subs.add(Sub(DateTime.now().microsecondsSinceEpoch.toString(), n, ph,
          p[0] as String, p[1] as int, day));
    });
    nameC.clear();
    phoneC.clear();
    FocusScope.of(context).unfocus();
  }

  void _edit(Sub s) {
    String pk = pkgs.any((p) => p[0] == s.pkg) ? s.pkg : pkgs[0][0] as String;
    final pc = TextEditingController(text: s.price.toString());
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('تعديل الاشتراك'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: pk,
              isExpanded: true,
              decoration: const InputDecoration(
                  labelText: 'الباقة', border: OutlineInputBorder()),
              items: pkgs
                  .map((p) => DropdownMenuItem(
                      value: p[0] as String,
                      child: Text('${p[0]} - ${p[1]} ج')))
                  .toList(),
              onChanged: (v) => set(() {
                pk = v!;
                pc.text = pkgs.firstWhere((p) => p[0] == v)[1].toString();
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pc,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  labelText: 'السعر (ج)', border: OutlineInputBorder()),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final v = int.tryParse(norm(pc.text));
                if (v == null || v <= 0) {
                  _msg('اكتب سعرًا صحيحًا');
                  return;
                }
                _change(() {
                  s.pkg = pk;
                  s.price = v;
                });
                Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pageAll = subs.where((s) => s.day == day).toList();
    final q = norm(search.text.trim());
    final list = q.isEmpty
        ? pageAll
        : pageAll
            .where((s) => norm('${s.name} ${s.phone} ${s.pkg} ${s.price}').contains(q))
            .toList();

    return Scaffold(
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(children: [
                    Expanded(
                      child: SizedBox(
                    height: 40,
                    child: TextField(
                      controller: search,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'بحث بالاسم أو الباقة أو السعر أو الرقم',
                        hintStyle: const TextStyle(fontSize: 13),
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: search.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => setState(search.clear)),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: EdgeInsets.zero,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none),
                      ),
                    ),
                  )),
                    const SizedBox(width: 2),
                    _cloudBtn(),
                  ]),
                ),
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [cs.primary, cs.primary.withOpacity(.75)]),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('المطلوب - يوم $day',
                              style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          Text('${fmt(_total(pageAll))} ج',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 26,
                                  fontWeight: FontWeight.bold)),
                        ]),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(12)),
                          child: Text('${pageAll.length} مشترك',
                              style: const TextStyle(color: Colors.white, fontSize: 13)),
                        ),
                      ],
                    ),
                    const Divider(color: Colors.white30, height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('الإجمالي الكلي لكل الأيام',
                            style: TextStyle(color: Colors.white70, fontSize: 12)),
                        Text('${fmt(_total(subs))} ج',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(
                    children: days.map((d) {
                      final sel = d == day;
                      final c = subs.where((s) => s.day == d).length;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => day = d),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: sel ? cs.primary : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('يوم $d',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: sel ? Colors.white : Colors.black87)),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: sel ? Colors.white : cs.primary,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text('$c',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: sel ? cs.primary : Colors.white)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                Expanded(
                  child: list.isEmpty
                      ? Center(
                          child: Text(
                              pageAll.isEmpty ? 'لا يوجد مشتركون في هذا اليوم' : 'لا توجد نتائج',
                              style: const TextStyle(color: Colors.black45)))
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                          itemCount: list.length,
                          itemBuilder: (_, i) => _card(list[i]),
                        ),
                ),
                _addBox(cs),
              ]),
      ),
    );
  }

  Widget _icon(IconData i, Color c, VoidCallback f, String tip) => IconButton(
        icon: Icon(i, color: c, size: 22),
        tooltip: tip,
        onPressed: f,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        visualDensity: VisualDensity.compact,
      );

  Widget _copyable(String text, String label, {required TextStyle style, bool ltr = false}) =>
      InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: text));
          _msg('تم نسخ $label');
        },
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: ltr ? TextDirection.ltr : null,
                style: style),
          ),
          const SizedBox(width: 5),
          const Icon(Icons.copy, size: 14, color: Colors.black38),
        ]),
      );

  Widget _card(Sub s) {
    final paid = s.paid;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: paid ? const Color(0xFFE3F5E8) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paid ? green : Colors.transparent, width: 1.2),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _copyable(s.phone, 'الرقم', ltr: true,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(s.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(s.pkg, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ),
        Text('${fmt(s.price)} ج',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: paid ? green : Colors.black87,
              decoration: paid ? TextDecoration.lineThrough : null,
              decorationThickness: 2,
            )),
        const SizedBox(width: 2),
        _icon(Icons.check_circle, paid ? green : Colors.black38,
            () => _change(() => s.paid = !s.paid), 'تم الدفع'),
        _icon(Icons.edit, Colors.blueGrey, () => _edit(s), 'تعديل'),
        _icon(Icons.delete, Colors.redAccent, () => _delete(s), 'حذف'),
      ]),
    );
  }

  InputDecoration _dec(String h) => InputDecoration(
        hintText: h,
        hintStyle: const TextStyle(fontSize: 13),
        isDense: true,
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      );

  Widget _addBox(ColorScheme cs) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 8)],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Align(
            alignment: Alignment.centerRight,
            child: Text('الإضافة إلى: يوم $day',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold, color: cs.primary)),
          ),
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.black26),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(children: [
              Expanded(
                flex: 4,
                child: TextField(
                  controller: nameC,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    hintText: 'الاسم',
                    hintStyle: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: cs.primary),
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 11),
                  ),
                ),
              ),
              Container(width: 1, height: 24, color: Colors.black26),
              _hbtn(Icons.undo, _undoS.isNotEmpty, _undo, 'تراجع'),
              _hbtn(Icons.redo, _redoS.isNotEmpty, _redo, 'إعادة'),
              Container(width: 1, height: 24, color: Colors.black26),
              Expanded(
                flex: 5,
                child: TextField(
                  controller: phoneC,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(15)
                  ],
                  decoration: _dec('رقم التلفون'),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.black26),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: addPkg,
                    isExpanded: true,
                    isDense: true,
                    iconSize: 18,
                    style: const TextStyle(fontSize: 13, color: Colors.black87),
                    items: [
                      for (var i = 0; i < pkgs.length; i++)
                        DropdownMenuItem(
                            value: i, child: Text('${pkgs[i][0]} - ${pkgs[i][1]} ج'))
                    ],
                    onChanged: (v) => setState(() => addPkg = v!),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 44,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: green,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                ),
                onPressed: _add,
                icon: const Icon(Icons.add, size: 26),
                label: const Text('إضافة',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ),
          ]),
        ]),
      );
}
