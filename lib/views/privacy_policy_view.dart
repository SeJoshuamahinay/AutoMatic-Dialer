import 'package:material_ui/material_ui.dart';

class PrivacyPolicyView extends StatelessWidget {
  const PrivacyPolicyView({super.key});

  static const _lastUpdated = 'November 4, 2026';
  static const _companyName = 'Lenderly'; // TODO: confirm registered entity name
  static const _companyAddress = '[COMPANY ADDRESS]'; // TODO: fill in
  static const _contactEmail = 'privacy@lenderly.ph'; // TODO: confirm DPO/contact email

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Privacy Policy',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.purple,
        foregroundColor: Colors.white,
        elevation: 2,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Last updated: $_lastUpdated',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
            const SizedBox(height: 16),
            const _Section(
              title: 'Introduction',
              body:
                  'This Privacy Policy describes how $_companyName ("the Company", "We", "Us", '
                  'or "Our") collects, uses, discloses, and protects information through the '
                  'Lenderly Dialer application ("the App"), in compliance with the Philippine '
                  'Data Privacy Act of 2012 (Republic Act No. 10173) and its Implementing Rules '
                  'and Regulations.\n\n'
                  'The App is an internal field-operations tool issued to Our employees and '
                  'authorized agents to manage collections, borrower follow-ups, attendance, '
                  'and related work activities. By using the App, You agree to the collection '
                  'and use of information as described in this Policy.',
            ),
            const _Section(
              title: 'Definitions',
              body:
                  '• "App" means the Lenderly Dialer mobile application.\n'
                  '• "Agent" or "You" means the employee or authorized user operating the App.\n'
                  '• "Borrower" means an individual whose loan or account is handled through the App.\n'
                  '• "Personal Data" means any information relating to an identified or identifiable individual.\n'
                  '• "Sensitive Personal Information" has the meaning given under R.A. 10173.\n'
                  '• "Device" means the mobile device on which the App is installed.',
            ),
            const _Section(
              title: 'Information We Collect',
              body:
                  'Account & Agent Data: employee name, username/employee ID, login credentials, '
                  'auth tokens, work schedule, and break/attendance records.\n\n'
                  'Location Data: precise (GPS) and approximate location, including background '
                  'location while the App is in use during work hours, to support field visit '
                  'routing, attendance verification, and supervisor tracking of field agents.\n\n'
                  'Call & SMS Data: call session logs (duration, outcome, timestamps) and SMS '
                  'messages sent to or received from borrowers, used to record collection '
                  'activity and send borrower notifications.\n\n'
                  'Borrower & Loan Data: borrower name, contact number, address, loan/account '
                  'details, visit requests, and follow-up notes entered by the Agent in the '
                  'course of collection work.\n\n'
                  'Photos & Attachments: images or documents You upload for reimbursement '
                  'requests, borrower verification, or loan documentation.\n\n'
                  'Device & Usage Data: device model, OS version, app version, IP address, '
                  'crash/diagnostic logs, and push-notification tokens.',
            ),
            const _Section(
              title: 'How We Use Your Information',
              body:
                  '• To operate and maintain the App\'s collection, dialing, and field-tracking features.\n'
                  '• To verify agent attendance, location, and work activity during duty hours.\n'
                  '• To route and record borrower calls, SMS, and visit requests.\n'
                  '• To process reimbursement and loan-document submissions.\n'
                  '• To send You work-related notifications and alerts.\n'
                  '• To maintain security, prevent fraud, and comply with legal and regulatory obligations.\n'
                  '• To analyze usage and improve the App\'s features and performance.',
            ),
            const _Section(
              title: 'Legal Basis for Processing',
              body:
                  'We process Personal Data on the basis of: Your consent as an Agent of the '
                  'Company; the necessity of processing to fulfill Your employment contract and '
                  'job function; compliance with legal obligations (including lending and labor '
                  'regulations); and Our legitimate business interests in operating collection '
                  'and field operations, consistent with R.A. 10173.',
            ),
            const _Section(
              title: 'Sharing and Disclosure',
              body:
                  'We do not sell Your Personal Data. We may share information with:\n\n'
                  '• Internal supervisors and authorized Company personnel for operational oversight.\n'
                  '• Service providers who support Our infrastructure (e.g. hosting, SMS gateway, '
                  'cloud storage), bound by confidentiality and data-protection obligations.\n'
                  '• Government or regulatory authorities when required by law, court order, or '
                  'valid legal process.\n'
                  '• Another entity in the event of a merger, acquisition, or asset transfer '
                  'involving the Company, with notice to You.',
            ),
            const _Section(
              title: 'Data Retention',
              body:
                  'We retain Personal Data only for as long as necessary to fulfill the purposes '
                  'described in this Policy, to comply with legal, accounting, or regulatory '
                  'requirements, or to resolve disputes. Location and call logs are retained in '
                  'accordance with Our internal records-retention schedule.',
            ),
            const _Section(
              title: 'Data Security',
              body:
                  'We implement reasonable organizational, physical, and technical safeguards '
                  'to protect Personal Data against unauthorized access, alteration, disclosure, '
                  'or destruction. However, no method of electronic transmission or storage is '
                  '100% secure, and We cannot guarantee absolute security.',
            ),
            const _Section(
              title: 'Your Rights Under R.A. 10173',
              body:
                  'Subject to applicable law, You have the right to: be informed of Our '
                  'processing of Your Personal Data; access Your data; request correction of '
                  'inaccurate data; object to processing; request erasure or blocking of data; '
                  'data portability; and file a complaint with the National Privacy Commission. '
                  'To exercise these rights, contact Us using the details below.',
            ),
            const _Section(
              title: "Children's Privacy",
              body:
                  'The App is intended for use by Our employees and authorized agents only and '
                  'is not directed at children. We do not knowingly collect Personal Data from '
                  'individuals under 18 years of age.',
            ),
            const _Section(
              title: 'Changes to This Policy',
              body:
                  'We may update this Privacy Policy from time to time. Changes will be posted '
                  'in the App with an updated "Last updated" date. Continued use of the App '
                  'after changes take effect constitutes acceptance of the revised Policy.',
            ),
            _Section(
              title: 'Contact Us',
              body:
                  'If You have questions about this Privacy Policy or wish to exercise Your '
                  'data privacy rights, contact Us at:\n\n'
                  '$_companyName\n'
                  '$_companyAddress\n'
                  'Email: $_contactEmail',
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String body;

  const _Section({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(fontSize: 14, height: 1.5)),
        ],
      ),
    );
  }
}
