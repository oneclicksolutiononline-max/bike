import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../data/countries.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import 'modals.dart' show showBikeSheet;
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// The values asked for at sign-up, also used to edit the profile.
class ProfileForm extends ChangeNotifier {
  final firstName = TextEditingController();
  final surname = TextEditingController();
  final phone = TextEditingController();
  String country = 'India';
  DateTime? birthDate;

  void fill(Map<String, dynamic> d) {
    firstName.text = '${d['first_name'] ?? ''}';
    surname.text = '${d['surname'] ?? ''}';
    birthDate = DateTime.tryParse('${d['birth_date'] ?? ''}');
    if (dialCodes.containsKey(d['country'])) country = '${d['country']}';
    final full = '${d['phone'] ?? ''}';
    final dial = dialCodes[country]!;
    phone.text =
        full.startsWith(dial) ? full.substring(dial.length).trim() : full;
    notifyListeners();
  }

  void set({String? country, DateTime? birthDate}) {
    this.country = country ?? this.country;
    this.birthDate = birthDate ?? this.birthDate;
    notifyListeners();
  }

  String? get problem {
    if (firstName.text.trim().isEmpty) return 'Enter your name.';
    if (surname.text.trim().isEmpty) return 'Enter your surname.';
    if (birthDate == null) return 'Choose your date of birth.';
    final now = DateTime.now();
    if (birthDate!.isAfter(DateTime(now.year - 18, now.month, now.day))) {
      return 'My Bike is for people of 18 or older.';
    }
    if (phone.text.replaceAll(RegExp(r'\D'), '').length < 6) {
      return 'Enter your mobile number.';
    }
    return null;
  }

  Map<String, dynamic> get values => {
        'first_name': firstName.text.trim(),
        'surname': surname.text.trim(),
        'birth_date': birthDate == null ? null : Fmt.ymd(birthDate!),
        'country': country,
        'phone': phone.text.trim().isEmpty
            ? null
            : phone.text.trim().startsWith('+')
                ? phone.text.trim()
                : '${dialCodes[country]} ${phone.text.trim()}',
      };

  @override
  void dispose() {
    firstName.dispose();
    surname.dispose();
    phone.dispose();
    super.dispose();
  }
}

class ProfileFormFields extends StatelessWidget {
  final ProfileForm form;
  final String email;
  const ProfileFormFields({super.key, required this.form, required this.email});

  Future<void> _date(BuildContext context) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: form.birthDate ?? DateTime(now.year - 25),
      firstDate: DateTime(now.year - 110),
      lastDate: now,
      initialDatePickerMode: DatePickerMode.year,
      helpText: 'Date of birth',
    );
    if (d != null) form.set(birthDate: d);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: form,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: TextField(
                    controller: form.firstName,
                    textCapitalization: TextCapitalization.words,
                    autofillHints: const [AutofillHints.givenName],
                    decoration: InputDecoration(labelText: tr('Name'))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                    controller: form.surname,
                    textCapitalization: TextCapitalization.words,
                    autofillHints: const [AutofillHints.familyName],
                    decoration: InputDecoration(labelText: tr('Surname'))),
              ),
            ]),
            const SizedBox(height: 10),
            PickField(
                label: 'Date of birth',
                value: form.birthDate == null
                    ? null
                    : Fmt.date(Fmt.ymd(form.birthDate!)),
                icon: CupertinoIcons.calendar,
                onTap: () => _date(context)),
            const SizedBox(height: 10),
            PickField(label: 'Email', value: email, onTap: null),
            const SizedBox(height: 10),
            PickField(
                label: 'Country',
                value: form.country,
                icon: CupertinoIcons.chevron_down,
                onTap: () async {
                  final c = await showBikeSheet<String>(
                      context, 'Country', _CountryList(selected: form.country));
                  if (c != null) form.set(country: c);
                }),
            const SizedBox(height: 10),
            TextField(
                controller: form.phone,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumberNational],
                decoration: InputDecoration(
                    labelText: tr('Mobile number'),
                    prefixText: '${dialCodes[form.country]}  ')),
          ],
        ),
      );
}

/// Looks like a text field but opens a picker.
class PickField extends StatelessWidget {
  final String label;
  final String? value;
  final IconData? icon;
  final VoidCallback? onTap;
  const PickField(
      {super.key,
      required this.label,
      required this.value,
      this.icon,
      required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        child: GestureDetector(
          onTap: onTap == null
              ? null
              : () {
                  FocusScope.of(context).unfocus();
                  onTap!();
                },
          child: InputDecorator(
            isEmpty: value == null,
            decoration: InputDecoration(
                labelText: tr(label),
                suffixIcon: icon == null
                    ? null
                    : Icon(icon, size: 19, color: context.palette.muted)),
            child: value == null
                ? null
                : Text(value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: Type.body,
                        color: onTap == null ? context.palette.muted : null)),
          ),
        ),
      );
}

class _CountryList extends StatefulWidget {
  final String selected;
  const _CountryList({required this.selected});
  @override
  State<_CountryList> createState() => _CountryListState();
}

class _CountryListState extends State<_CountryList> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final list = dialCodes.keys
        .where((c) => c.toLowerCase().contains(_q.toLowerCase()))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
            autofocus: true,
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: InputDecoration(
                hintText: tr('Search'),
                prefixIcon: Icon(CupertinoIcons.search, size: 20))),
        const SizedBox(height: 14),
        Section(children: [
          for (final c in list)
            RowTile(
                title: c,
                value: dialCodes[c],
                trailing: c == widget.selected
                    ? Icon(CupertinoIcons.checkmark_alt,
                        color: context.palette.accent, size: 20)
                    : null,
                onTap: () => Navigator.pop(context, c)),
        ]),
      ],
    );
  }
}
