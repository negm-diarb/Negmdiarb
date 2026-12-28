import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const NegmDerbApp());
}

class NegmDerbApp extends StatelessWidget {
  const NegmDerbApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'نجم ديرب',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
      ),
      home: const BusinessesHomeScreen(),
    );
  }
}

class BusinessesHomeScreen extends StatefulWidget {
  const BusinessesHomeScreen({super.key});

  @override
  State<BusinessesHomeScreen> createState() => _BusinessesHomeScreenState();
}

class _BusinessesHomeScreenState extends State<BusinessesHomeScreen> {
  String selectedCategory = 'all';
  String searchQuery = '';

  final Map<String, String> categories = const {
    'all': 'الكل',
    'shop': 'محلات',
    'restaurant': 'مطاعم',
    'pharmacy': 'صيدليات',
    'clinic': 'عيادات',
    'workshop': 'ورش',
  };

  Map<String, dynamic> _docMap(QueryDocumentSnapshot doc) {
    final raw = doc.data();
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return <String, dynamic>{};
  }

  Future<void> _trackAndLaunch({
    required String businessId,
    required String eventType,
    required Uri uri,
  }) async {
    try {
      await FirebaseFirestore.instance.collection('leads_events').add({
        'business_id': businessId,
        'event_type': eventType,
        'source_screen': 'home_list',
        'created_at': FieldValue.serverTimestamp(),
      });
    } catch (_) {}

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  bool _isSubscriptionActive(Map<String, dynamic> data) {
    final status = (data['subscription_status'] ?? 'trial').toString();
    if (status == 'active') return true;
    if (status == 'trial') {
      final ts = data['trial_ends_at'];
      if (ts is Timestamp) {
        return DateTime.now().isBefore(ts.toDate());
      }
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final Stream<QuerySnapshot> businessesStream =
        FirebaseFirestore.instance.collection('businesses').snapshots();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('نجم ديرب')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'ابحث عن محل، مطعم، صيدلية، عيادة، أو ورشة...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => searchQuery = value.trim()),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: categories.entries.map((entry) {
                  final active = selectedCategory == entry.key;
                  return Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text(entry.value),
                      selected: active,
                      onSelected: (_) => setState(() => selectedCategory = entry.key),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: businessesStream,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return const Center(child: Text('تعذر تحميل البيانات'));
                  }

                  final allDocs = snapshot.data?.docs ?? const <QueryDocumentSnapshot>[];
                  final filteredDocs = allDocs.where((doc) {
                    final data = _docMap(doc);
                    final name = (data['name'] ?? '').toString();
                    final cat = (data['category'] ?? 'shop').toString();
                    final matchesCategory =
                        selectedCategory == 'all' || cat == selectedCategory;
                    final matchesSearch =
                        searchQuery.isEmpty || name.contains(searchQuery);
                    return matchesCategory && matchesSearch;
                  }).toList();

                  filteredDocs.sort((a, b) {
                    final aActive = _isSubscriptionActive(_docMap(a)) ? 1 : 0;
                    final bActive = _isSubscriptionActive(_docMap(b)) ? 1 : 0;
                    return bActive.compareTo(aActive);
                  });

                  if (filteredDocs.isEmpty) {
                    return const Center(child: Text('لا توجد أنشطة مطابقة حالياً'));
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: filteredDocs.length,
                    itemBuilder: (context, index) {
                      final doc = filteredDocs[index];
                      final data = _docMap(doc);
                      final name = (data['name'] ?? 'بدون اسم').toString();
                      final phone = (data['phone'] ?? '').toString();
                      final whatsapp = (data['whatsapp'] ?? phone).toString();
                      final lat = ((data['lat'] ?? 0) as num).toDouble();
                      final lng = ((data['lng'] ?? 0) as num).toDouble();
                      final activeSub = _isSubscriptionActive(data);

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          title: Text(name),
                          subtitle: Text(
                            activeSub
                                ? 'اشتراك / فترة مجانية سارية'
                                : 'بانتظار تجديد الاشتراك',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (phone.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.call),
                                  onPressed: () => _trackAndLaunch(
                                    businessId: doc.id,
                                    eventType: 'call',
                                    uri: Uri(scheme: 'tel', path: phone),
                                  ),
                                ),
                              if (whatsapp.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.chat),
                                  onPressed: () {
                                    final clean =
                                        whatsapp.replaceAll(RegExp(r'[^0-9]'), '');
                                    _trackAndLaunch(
                                      businessId: doc.id,
                                      eventType: 'whatsapp',
                                      uri: Uri.parse('https://wa.me/$clean'),
                                    );
                                  },
                                ),
                              if (lat != 0 || lng != 0)
                                IconButton(
                                  icon: const Icon(Icons.location_on),
                                  onPressed: () => _trackAndLaunch(
                                    businessId: doc.id,
                                    eventType: 'map',
                                    uri: Uri.parse(
                                      'https://www.google.com/maps/search/?api=1&query=$lat,$lng',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
