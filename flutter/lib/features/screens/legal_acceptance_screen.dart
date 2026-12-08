import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/features/auth/services/legal_consent.dart';

class LegalAcceptanceScreen extends StatefulWidget {
  final VoidCallback onAccepted;

  const LegalAcceptanceScreen({super.key, required this.onAccepted});

  @override
  State<LegalAcceptanceScreen> createState() => _LegalAcceptanceScreenState();
}

class _LegalAcceptanceScreenState extends State<LegalAcceptanceScreen> {
  bool _agreedToTerms = false;
  bool _isSaving = false;

  Future<void> _handleAccept() async {
    if (!_agreedToTerms || _isSaving) return;

    setState(() => _isSaving = true);
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;

      if (user == null) {
        throw StateError('Sign in is required to accept the legal terms.');
      }
      final email = user.email;
      if (email == null || email.isEmpty) {
        throw StateError('A verified email is required to save consent.');
      }

      final metadataFullName = user.userMetadata?['full_name']?.toString();
      final ageConfirmedAt = user.userMetadata?['age_confirmed_at']?.toString();
      final now = DateTime.now().toUtc().toIso8601String();
      await client
          .from('profiles')
          .upsert(
            {
              'id': user.id,
              'email': email,
              'age_confirmed_at': ageConfirmedAt,
              'full_name': legalConsentProfileName(
                metadataFullName: metadataFullName,
                email: email,
              ),
              'accepted_legal_version': requiredLegalVersion,
              'accepted_legal_at': now,
              'legal_acceptance_required': false,
            },
            onConflict: 'id',
            ignoreDuplicates: true,
          );
      await client
          .from('profiles')
          .update({
            'accepted_legal_version': requiredLegalVersion,
            'accepted_legal_at': now,
            'legal_acceptance_required': false,
          })
          .eq('id', user.id);

      if (!mounted) return;
      widget.onAccepted();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not record acceptance: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Terms & Privacy'),
          automaticallyImplyLeading: false,
          bottom: const TabBar(
            tabs: [
              Tab(text: 'EULA & Terms'),
              Tab(text: 'Privacy Policy'),
            ],
          ),
        ),
        body: Column(
          children: [
            const Expanded(
              child: TabBarView(
                children: [
                  _LegalScrollView(text: _eulaFullText),
                  _LegalScrollView(text: _privacyPolicyFullText),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 8,
                    offset: Offset(0, -2),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CheckboxListTile(
                      value: _agreedToTerms,
                      onChanged: (val) =>
                          setState(() => _agreedToTerms = val ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'I have read and agree to the PickApp End User License Agreement, Marketplace Terms, and Privacy Policy.',
                        style: TextStyle(fontSize: 13.5),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: (_agreedToTerms && !_isSaving)
                            ? _handleAccept
                            : null,
                        child: _isSaving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Accept & Continue'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegalScrollView extends StatelessWidget {
  final String text;

  const _LegalScrollView({required this.text});

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          text,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
        ),
      ),
    );
  }
}

const String _eulaFullText = '''
   PICKAPP END USER LICENSE AGREEMENT AND TERMS OF SERVICE
Effective Date: 6/12/2026
Last Updated: 6/12/2026
This End User License Agreement and Terms of Service (EULA) is a binding legal agreement between you ("Rider," "Client," or "Merchant") and PickApp, the operator of the PickApp mobile application and related services.
By downloading, installing, accessing, or using the PickApp mobile application (the "App") or placing an order through the platform, you confirm that you have read, understood, and agreed to be bound by this Agreement. If you do not agree to these terms, do not install, access, or use the App.
1. Platform Role, Third-Party Stores, and Independent Riders
1.1 Technology Marketplace Intermediary. PickApp operates an on-demand digital marketplace platform that connects members of the public ("Clients") with participating third-party stores, vendors, and merchants ("Stores") and independent delivery personnel ("Riders"). PickApp acts strictly as a technology intermediary and facilitator. PickApp is not a retail merchant, manufacturer, warehouse, food or goods supplier, or courier employer.
1.2 Third-Party Store Responsibility. All products, goods, and listings displayed on the App are offered, priced, prepared, packaged, and sold by independent third-party Stores. PickApp does not manufacture, inspect, endorse, or warrant the quality, condition, freshness, safety, legality, authenticity, or availability of any goods sold by Stores. Any claim, warranty, or defect relating to a product lies strictly between you and the relevant Store.
1.3 Pictorial Evidence and Delivery Confirmation. Where the App provides photographic or visual proof of an item at pickup or drop-off ("Pictorial Evidence"), such evidence is provided to promote transparency and verification. By reviewing Pictorial Evidence and confirming pickup or delivery within the App, you acknowledge and consent to the condition and authenticity of the package as presented. PickApp shall not be liable for product damage or defects occurring prior to Rider collection or accepted upon Client confirmation.
1.4 Independent Riders. Riders using the PickApp platform are independent contractors and self-employed delivery agents, not employees, agents, partners, or representatives of PickApp. PickApp does not control the personal conduct or day-to-day operations of Riders outside standard platform dispatch rules. To the maximum extent permitted by applicable law, PickApp shall not be held liable for the independent acts, omissions, delays, negligence, or misconduct of Riders or Stores.
2. Pricing, Taxes, and Delivery Fees
2.1 Item Pricing and Store Taxes. The prices of all items listed on PickApp are determined solely by the respective Store. Any applicable taxes, levies, packaging charges, or statutory fees on goods are determined and applied strictly by the Store.
2.2 Delivery Fees. Delivery fees are calculated dynamically based primarily on the distance between the Store's pickup location and your designated drop-off location, along with applicable route and platform rates displayed to you prior to order confirmation.
2.3 Price Changes. Stores and PickApp reserve the right to update item prices or delivery rates at any time prior to order placement. Once you confirm an order, the total itemized price and delivery fee displayed at checkout apply to that transaction unless modified with your consent.
3. Payments, Cancellations, and Refunds
3.1 Payment to the Store. Payments for ordered goods shall be made to the Store upon pickup of the goods once the order has been confirmed by the Client in accordance with the payment method selected in the App (such as mobile money, cash on pickup/delivery, or other supported payment channels).
3.2 Payment to the Rider. Once delivery is completed and you are in physical possession of the package, you are required to pay the Rider the full applicable delivery fee as displayed at checkout (unless prepaid through an approved in-app payment method).
3.3 In-Transit Cancellation Compensation Fee. If you cancel an order while the package is en transit, you agree to pay a cancellation compensation fee equal to fifty percent (50%) of the total delivery fee. This compensation fee is payable solely to compensate the Rider for fuel, travel time, and inconvenience incurred. If a Store has already prepared or dispatched perishable or custom goods, you may also remain liable for non-recoverable item costs.
3.4 Failed Delivery at Drop-Off. You must provide an accurate delivery pin and remain reachable at the drop-off location. If a Rider arrives at the designated drop-off location and is unable to reach you or complete delivery after a reasonable waiting period, the order may be marked as a failed delivery, and you remain responsible for the applicable delivery/compensation fees.
3.5 Refunds and Disputes. Refunds, replacements, or price adjustments for Store items are governed by the respective Store's refund policy and require agreement by the Store following verification of the issue. PickApp may assist in facilitating communication between you, the Store, and the Rider, but PickApp is not obligated to issue refunds out of its own funds for Store-supplied goods.
4. License Grant and Intellectual Property
4.1 Limited License. Subject to your compliance with this Agreement, PickApp grants you a limited, non-exclusive, non-transferable, non-sublicensable, revocable license to download, install, and use the App on a mobile device that you own or control solely for your personal or authorized internal business use.
4.2 Restrictions. You agree that you will not:
    • Copy, modify, adapt, translate, or create derivative works based on the App;
    • Reverse-engineer, decompile, disassemble, or attempt to extract the source code of the App;
    • Rent, lease, lend, sell, redistribute, or sublicense access to the App;
    • Use automated scripts, bots, scrapers, or data-mining tools to extract pricing, store data, or platform information; or
    • Remove, obscure, or alter any copyright, trademark, or proprietary notices within the App.
4.3 Intellectual Property Ownership. All rights, title, and interest in and to the App—including its software code, user interface, graphics, databases, trade names, logos, and trademarks—are and shall remain the exclusive property of PickApp and its licensors.
5. User Accounts and Eligibility
5.1 Eligibility. You must be at least eighteen (18) years old and possess the legal capacity to enter into a binding contract under the laws of the Republic of Zambia to create a PickApp account.
5.1.1 Age confirmation. New account registration requires an explicit confirmation that you are at least eighteen (18). PickApp records the time of this confirmation with your profile.
5.2 Account Registration and Security. You agree to provide accurate, current, and complete information when creating an account (including your name, active phone number, and delivery details) and to keep that information updated. You are responsible for safeguarding your account credentials and for all activities occurring under your account.
6. Prohibited Items and Acceptable Use
6.1 Prohibited Goods. You may not use PickApp to order, purchase, send, or transport any illegal, dangerous, or restricted items, including but not limited to:
    • Narcotics, illegal drugs, or unauthorized controlled substances;
    • Firearms, ammunition, weapons, explosives, or fireworks;
    • Stolen property or counterfeit goods;
    • Hazardous, toxic, flammable, or biological materials;
    • Live animals, human beings or human remains; or
    • Alcohol, tobacco, prescription medications, or age-restricted/regulated items where prohibited by law or without valid legal verification.
6.2 Prohibited Conduct. You agree not to place fraudulent or prank orders, manipulate GPS/location data, evade payment of Store or Rider fees, harass or threaten Riders or Store staff, or interfere with the security or servers of the PickApp platform.
7. Disclaimers and Availability
7.1 "As Is" and "As Available" Basis. To the fullest extent permitted by law, the App and all platform services are provided on an "AS IS" and "AS AVAILABLE" basis without warranties of any kind, whether express or implied, including implied warranties of merchantability, fitness for a particular purpose, or non-infringement.
7.2 Delivery Estimates and Force Majeure. Displayed delivery times, map routes, and estimated arrival windows are estimates only and are not guaranteed. PickApp is not responsible for delays or service interruptions caused by traffic congestion, severe weather, road closures, telecommunications or power outages, Store preparation delays, civil disturbances, or other events beyond PickApp's reasonable control.
8. Limitation of Liability and Indemnification
8.1 Exclusion of Consequential Damages. To the maximum extent permitted under Zambian law, PickApp, its directors, officers, shareholders, and affiliates shall not be liable for any indirect, incidental, special, punitive, or consequential damages—including loss of profits, loss of data, personal injury, or property damage—arising out of or related to your use of the App, third-party Stores, or independent Riders.
8.2 Cap on Direct Liability. Where PickApp is found legally liable for any claim arising out of or relating to this Agreement or a specific order, PickApp's total aggregate liability shall not exceed the total amount of delivery or platform fees actually paid by you to PickApp for the specific transaction giving rise to the claim during the three (3) months preceding the event.
8.3 Indemnification. You agree to defend, indemnify, and hold harmless PickApp and its officers, directors, and affiliates from and against any claims, damages, losses, liabilities, fines, and legal expenses arising out of: (a) your breach of this Agreement; (b) your violation of any law or third-party right; (c) any prohibited item ordered or dispatched through your account; or (d) any dispute between you and a Store or Rider caused by your conduct.
9. Privacy and Data Protection
Your use of PickApp is also governed by our Privacy Policy, which explains how we collect, store, process, and protect your personal information—including your name, phone number, device push-notification tokens, real-time GPS location data, payment records, and delivery verification photographs—in accordance with the Data Protection Act, 2021 of the Republic of Zambia. By using the App, you consent to such data processing as necessary to fulfill orders and operate the platform.
10. Suspension, Termination, and Amendments
10.1 Suspension or Termination. PickApp may, at its sole discretion and without prior notice, suspend, restrict, or terminate your account and license to use the App if you breach this Agreement, fail to pay owed Store or Rider fees, engage in fraud or abuse, or pose a safety or legal risk to Riders, Stores, or the platform. You may stop using the App and request account deletion at any time.
10.2 Amendments to This Agreement. We reserve the right to modify or update this Agreement from time to time. When we make material changes, we will notify you through an in-app notice or via your registered contact details. Your continued access to or use of the App after the effective date of the revised Agreement constitutes your acceptance of the updated terms.
11. Governing Law, Dispute Resolution, and General Provisions
11.1 Governing Law. This Agreement and any dispute or claim arising out of or in connection with it shall be governed by and construed in accordance with the laws of the Republic of Zambia.
11.2 Dispute Resolution. In the event of any dispute arising out of this Agreement, the parties shall first attempt in good faith to resolve the matter amicably through PickApp customer support or mediation within fourteen (14) days. If unresolved, the dispute shall be submitted to the exclusive jurisdiction of the competent courts situated in Lusaka, Zambia.
11.3 Severability. If any provision of this Agreement is held by a court of competent jurisdiction to be invalid, illegal, or unenforceable, the remaining provisions shall continue in full force and effect.
11.4 Entire Agreement. This Agreement, together with our Privacy Policy and any checkout terms displayed in the App, constitutes the entire agreement between you and PickApp regarding your use of the App and supersedes all prior understandings or agreements.
11.5 Contact Information. For questions, support, or legal notices regarding this Agreement, please contact us at:
   
''';

const String _privacyPolicyFullText = '''
PICKAPP PRIVACY POLICY

1. DATA WE COLLECT
In accordance with Zambia's Data Protection Act, 2021, PickApp collects only data necessary to fulfill deliveries:
• Account info (name, phone number, email, and the time you confirmed the age requirement);
• GPS location data (pickup/drop-off pins and live delivery tracking);
• Pickup and drop-off verification photos;
• Order, fee, and payment confirmation records;
• Device push tokens (Firebase Cloud Messaging) for order status alerts.

2. HOW WE USE & SHARE DATA
We use your data to process orders, calculate distance-based delivery fees, send system push notifications, and resolve delivery disputes. We do not sell your personal data. necessary order details are shared only with the fulfilling Store, assigned Rider, and infrastructure providers: Supabase (authentication and database), Google Firebase Cloud Messaging (push delivery), OpenStreetMap's Nominatim service (place search and reverse geocoding), OpenStreetMap's tile service (map display), the public OSRM routing service (route estimates), and MTN MoMo or Airtel Money when you initiate a mobile-money payment. These services receive network requests that may expose your device IP address and the location, search, contact, or payment data needed to provide their function. Registration drafts for name, phone, email, and account role are saved locally in encrypted device storage for up to seven days; checkout address, coordinates, and selected payment method are retained there for up to 24 hours. Passwords and payment credentials are never saved in drafts; drafts are removed after successful registration or order creation.

Verification photos are uploaded to PickApp storage for order proof and dispute handling. Contact PickApp support to request access, correction, or deletion of account data and uploaded media, subject to legal and transaction-record retention requirements.

3. YOUR RIGHTS & ACCOUNT DELETION
Under the Data Protection Act, 2021, you have the right to access, correct, or request deletion of your personal data, or withdraw consent, by contacting our privacy support team.
''';
