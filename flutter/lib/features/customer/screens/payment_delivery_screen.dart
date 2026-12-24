import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:pickapp/features/customer/models/delivery_location.dart';
import 'package:pickapp/features/customer/services/delivery_draft_store.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/models/cart_actions.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/screens/map_location_picker_screen.dart';
import 'package:pickapp/features/customer/screens/rider_matching_screen.dart';
import 'package:pickapp/features/customer/widgets/product_variant_options.dart';
import 'package:pickapp/features/customer/widgets/checkout_progress.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/features/customer/services/place_search_service.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/features/services/order_repository.dart';
import 'package:pickapp/shared/models/order_model.dart';

enum CustomerPaymentMethod { airtelMoney, mtnMomo }

extension CustomerPaymentMethodLabel on CustomerPaymentMethod {
  String get label => switch (this) {
    CustomerPaymentMethod.airtelMoney => 'Airtel Money',
    CustomerPaymentMethod.mtnMomo => 'MTN MoMo',
  };

  String get databaseValue => switch (this) {
    CustomerPaymentMethod.airtelMoney => 'airtel_money',
    CustomerPaymentMethod.mtnMomo => 'mtn_momo',
  };

  IconData get icon => switch (this) {
    CustomerPaymentMethod.airtelMoney => Icons.phone_android,
    CustomerPaymentMethod.mtnMomo => Icons.phone_android,
  };
}

class PaymentDeliveryScreen extends ConsumerStatefulWidget {
  const PaymentDeliveryScreen({
    super.key,
    this.initialOrderType = OrderType.catalog,
  });

  final OrderType initialOrderType;

  @override
  ConsumerState<PaymentDeliveryScreen> createState() =>
      _PaymentDeliveryScreenState();
}

class _PaymentDeliveryScreenState extends ConsumerState<PaymentDeliveryScreen> {
  static const _fallbackLocation = DeliveryLocation(
    latitude: -15.3875,
    longitude: 28.3228,
    address: 'Lusaka, Zambia',
  );

  final _addressController = TextEditingController();
  final _shopNameController = TextEditingController();
  final _pickupInstructionsController = TextEditingController();
  final _dropoffInstructionsController = TextEditingController();
  final _externalItemsController = TextEditingController();
  final _declaredValueController = TextEditingController();
  final _recipientPhoneController = TextEditingController();
  Timer? _suggestionDebounce;
  Timer? _draftSaveTimer;
  late final DeliveryDraftStore _draftStore;
  OrderType _orderType = OrderType.catalog;
  DeliveryLocation? _location;
  List<LocationSuggestion> _suggestions = const [];
  List<VendorPickupLocation> _vendorPickupLocations = const [];
  CustomerPaymentMethod _paymentMethod = CustomerPaymentMethod.airtelMoney;
  String? _locationError;
  String? _locationFailureCode;
  String? _pickupLocationError;
  bool _loadingLocation = true;
  bool _loadingSuggestions = false;
  bool _loadingPickupLocations = true;
  bool _submitting = false;
  bool _addressManuallyEdited = false;
  bool _draftCleared = false;
  bool _deliveryDraftExpired = false;
  int _locationRequestId = 0;

  @override
  void initState() {
    super.initState();
    _orderType = widget.initialOrderType;
    _draftStore = ref.read(deliveryDraftStoreProvider);
    unawaited(_initializeDeliveryForm());
    if (ref.read(cartProvider).isNotEmpty || _orderType == OrderType.catalog) {
      unawaited(_loadVendorPickupLocations());
    } else {
      _loadingPickupLocations = false;
    }
  }

  Future<void> _initializeDeliveryForm() async {
    final restored = await _restoreDeliveryDraft();
    if (!restored && mounted) await _loadCurrentLocation();
  }

  Future<bool> _restoreDeliveryDraft() async {
    try {
      final result = await _draftStore.loadWithStatus();
      final draft = result.draft;
      if (result.expired && mounted) {
        setState(() => _deliveryDraftExpired = true);
      }
      if (!mounted || draft == null) return false;
      CustomerPaymentMethod? method;
      for (final value in CustomerPaymentMethod.values) {
        if (value.databaseValue == draft.paymentMethod) {
          method = value;
          break;
        }
      }
      if (method == null) return false;
      final selectedMethod = method;

      final address = draft.address;
      setState(() {
        _paymentMethod = selectedMethod;
        _addressManuallyEdited = address.isNotEmpty;
        _loadingLocation = false;
        if (draft.latitude != null && draft.longitude != null) {
          _location = DeliveryLocation(
            latitude: draft.latitude!,
            longitude: draft.longitude!,
            address: address,
          );
        }
      });
      _addressController.text = address;
      return address.isNotEmpty;
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'delivery.draft.load');
      return false;
    }
  }

  void _scheduleDeliveryDraftSave() {
    _draftCleared = false;
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(
      const Duration(milliseconds: 400),
      _saveDeliveryDraft,
    );
  }

  Future<void> _saveDeliveryDraft() async {
    if (_draftCleared) return;
    try {
      final address = _addressController.text.trim();
      final location = _location;
      final locationIsCurrent = location != null && location.address == address;
      await _draftStore.save(
        address: address,
        paymentMethod: _paymentMethod.databaseValue,
        latitude: locationIsCurrent ? location.latitude : null,
        longitude: locationIsCurrent ? location.longitude : null,
      );
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'delivery.draft.save');
    }
  }

  Future<void> _clearDeliveryDraft() async {
    _draftSaveTimer?.cancel();
    _draftCleared = true;
    try {
      await _draftStore.clear();
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'delivery.draft.clear');
    }
  }

  @override
  void dispose() {
    _suggestionDebounce?.cancel();
    _draftSaveTimer?.cancel();
    unawaited(_saveDeliveryDraft());
    _addressController.dispose();
    _shopNameController.dispose();
    _pickupInstructionsController.dispose();
    _dropoffInstructionsController.dispose();
    _externalItemsController.dispose();
    _declaredValueController.dispose();
    _recipientPhoneController.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentLocation({bool force = false}) async {
    if (_addressManuallyEdited && !force) return;
    final requestId = ++_locationRequestId;
    if (force) _addressManuallyEdited = false;
    setState(() {
      _loadingLocation = true;
      _locationError = null;
      _locationFailureCode = null;
    });

    try {
      final source = ref.read(locationSourceProvider);
      final cachedPoint = await source.lastKnownPosition();
      if (cachedPoint != null) {
        _applyCurrentPoint(cachedPoint, requestId);
      }

      final currentPoint = await source.currentPosition();
      _applyCurrentPoint(currentPoint, requestId);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'delivery.current_location',
        includeCauseDetails: true,
      );
      if (mounted && requestId == _locationRequestId) {
        final failure = AppFailure.from(error);
        setState(() {
          _locationFailureCode = failure.code;
          _locationError = _location == null
              ? failure.message
              : 'Keeping the last available location. ${failure.message}';
        });
      }
    } finally {
      if (mounted && requestId == _locationRequestId) {
        setState(() => _loadingLocation = false);
      }
    }
  }

  void _applyCurrentPoint(LocationPoint point, int requestId) {
    if (!mounted || requestId != _locationRequestId || _addressManuallyEdited) {
      return;
    }

    final address =
        'Current location (${point.latitude.toStringAsFixed(5)}, '
        '${point.longitude.toStringAsFixed(5)})';
    final location = DeliveryLocation(
      latitude: point.latitude,
      longitude: point.longitude,
      address: address,
    );
    setState(() {
      _location = location;
      _locationError = null;
      _locationFailureCode = null;
      _suggestions = const [];
      _deliveryDraftExpired = false;
    });
    _addressController.value = TextEditingValue(
      text: address,
      selection: TextSelection.collapsed(offset: address.length),
    );
    _scheduleDeliveryDraftSave();
    unawaited(_resolveCurrentAddress(location, requestId));
  }

  Future<void> _resolveCurrentAddress(
    DeliveryLocation location,
    int requestId,
  ) async {
    try {
      final result = await ref
          .read(placeSearchServiceProvider)
          .reverseGeocode(LatLng(location.latitude, location.longitude));
      if (!_isCurrentLocation(location, requestId)) return;
      final resolved = DeliveryLocation(
        latitude: location.latitude,
        longitude: location.longitude,
        address: result.address,
      );
      setState(() {
        _location = resolved;
        _locationError = null;
        _locationFailureCode = null;
      });
      _addressController.value = TextEditingValue(
        text: resolved.address,
        selection: TextSelection.collapsed(offset: resolved.address.length),
      );
      _scheduleDeliveryDraftSave();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'delivery.reverse_geocode',
        includeCauseDetails: true,
      );
      if (!_isCurrentLocation(location, requestId)) return;
      setState(() {
        _locationError =
            'Using your coordinates. Could not look up a street '
            'address. ${AppFailure.from(error).message}';
        _locationFailureCode = null;
      });
    }
  }

  bool _isCurrentLocation(DeliveryLocation location, int requestId) {
    return mounted &&
        requestId == _locationRequestId &&
        !_addressManuallyEdited &&
        _location?.latitude == location.latitude &&
        _location?.longitude == location.longitude;
  }

  void _setLocation(DeliveryLocation location) {
    _locationRequestId++;
    _addressManuallyEdited = false;
    setState(() {
      _location = location;
      _locationError = null;
      _locationFailureCode = null;
      _suggestions = const [];
      _loadingLocation = false;
      _deliveryDraftExpired = false;
    });
    _addressController.value = TextEditingValue(
      text: location.address,
      selection: TextSelection.collapsed(offset: location.address.length),
    );
    _scheduleDeliveryDraftSave();
  }

  Future<void> _loadVendorPickupLocations() async {
    final productIds = ref
        .read(cartProvider)
        .values
        .map((item) => item.product.id)
        .toSet();
    if (productIds.isEmpty) {
      if (mounted) {
        setState(() {
          _loadingPickupLocations = false;
          _pickupLocationError = 'Your selection has no vendor pickup points.';
        });
      }
      return;
    }

    try {
      final locations = await ref
          .read(orderRepositoryProvider)
          .loadVendorPickupLocations(productIds)
          .timeout(const Duration(seconds: 12));
      if (!mounted) return;
      setState(() {
        _vendorPickupLocations = locations;
        _loadingPickupLocations = false;
        _pickupLocationError = locations.isEmpty
            ? 'Could not find pickup points for your selected vendors.'
            : null;
      });
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'delivery.load_pickup_locations',
        includeCauseDetails: true,
      );
      if (!mounted) return;
      setState(() {
        _loadingPickupLocations = false;
        _pickupLocationError = AppFailure.from(error).message;
      });
    }
  }

  Future<void> _retryLocation() async {
    final query = _addressController.text.trim();
    if (_addressManuallyEdited && query.length >= 3) {
      setState(() {
        _loadingSuggestions = true;
        _locationError = null;
        _locationFailureCode = null;
      });
      await _searchLocations(query);
      return;
    }
    await _loadCurrentLocation(force: true);
  }

  Future<void> _retryPickupLocations() async {
    setState(() {
      _loadingPickupLocations = true;
      _pickupLocationError = null;
    });
    await _loadVendorPickupLocations();
  }

  Future<void> _openLocationSettings() async {
    try {
      final source = ref.read(locationSourceProvider);
      final opened = _locationFailureCode == 'location_service_disabled'
          ? await source.openLocationSettings()
          : await source.openAppSettings();
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Open your device settings to update location access.',
            ),
          ),
        );
      }
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'delivery.open_location_settings',
        includeCauseDetails: true,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open settings. Update location access manually.',
            ),
          ),
        );
      }
    }
  }

  DeliveryQuote? _quoteFor(DeliveryLocation? location) {
    if (location == null ||
        _loadingPickupLocations ||
        _pickupLocationError != null) {
      return null;
    }
    return const DeliveryPricingService().calculateQuote(
      pickupLocations: _vendorPickupLocations,
      dropoff: LocationPoint(
        latitude: location.latitude,
        longitude: location.longitude,
      ),
    );
  }

  void _onAddressChanged(String value) {
    _locationRequestId++;
    _addressManuallyEdited = true;
    _suggestionDebounce?.cancel();
    _scheduleDeliveryDraftSave();
    final query = value.trim();
    if (query.length < 3) {
      setState(() {
        _suggestions = const [];
        _loadingSuggestions = false;
        _location = null;
        _locationError = null;
        _locationFailureCode = null;
        _loadingLocation = false;
        _deliveryDraftExpired = false;
      });
      return;
    }
    setState(() {
      _loadingSuggestions = true;
      _location = null;
      _locationError = null;
      _locationFailureCode = null;
      _loadingLocation = false;
      _deliveryDraftExpired = false;
    });
    _suggestionDebounce = Timer(
      const Duration(milliseconds: 800),
      () => unawaited(_searchLocations(query)),
    );
  }

  Future<void> _searchLocations(String query) async {
    try {
      final suggestions = await ref
          .read(placeSearchServiceProvider)
          .search(query);
      if (!mounted || _addressController.text.trim() != query) return;
      setState(() {
        _suggestions = suggestions;
        _loadingSuggestions = false;
      });
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'delivery.search_locations',
        includeCauseDetails: true,
      );
      if (!mounted || _addressController.text.trim() != query) return;
      setState(() {
        _suggestions = const [];
        _loadingSuggestions = false;
        _loadingLocation = false;
        _locationError = AppFailure.from(error).message;
      });
    }
  }

  Future<void> _openMapPicker() async {
    final current = _location ?? _fallbackLocation;
    final result = await Navigator.of(context).push<DeliveryLocation>(
      MaterialPageRoute<DeliveryLocation>(
        builder: (_) => MapLocationPickerScreen(
          initialLocation: current,
          initialLocationConfirmed: _location != null,
          pickupLocations: _vendorPickupLocations,
        ),
      ),
    );
    if (result != null && mounted) _setLocation(result);
  }

  Future<void> _continueToMatching(Map<String, CartItem> cart) async {
    if (_submitting) return;
    final location = _location;
    if (location == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a delivery location first')),
      );
      return;
    }
    if (cart.isEmpty) return;
    final quote = _quoteFor(location);
    if (quote == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _pickupLocationError ?? 'Waiting for vendor pickup locations.',
          ),
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final point = LocationPoint(
        latitude: location.latitude,
        longitude: location.longitude,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RiderMatchingScreen(
            quantities: aggregateCartQuantities(cart),
            cartItems: cart.values.toList(growable: false),
            location: location,
            locationPoint: point,
            paymentMethod: _paymentMethod.databaseValue,
            deliveryQuote: quote,
            subtotal: cart.values.fold<double>(
              0,
              (total, item) => total + item.total,
            ),
            onOrderCreated: () => unawaited(_clearDeliveryDraft()),
          ),
        ),
      );
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'delivery.open_matching');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(error).message)));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final subtotal = cart.values.fold<double>(
      0,
      (total, item) => total + item.total,
    );
    final quote = _quoteFor(_location);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          switch (_orderType) {
            OrderType.catalog => 'Payment & delivery',
            OrderType.externalMerchant => 'Unlisted store pickup',
            OrderType.peerToPeer => 'Home-to-home delivery',
          },
        ),
      ),
      body: cart.isEmpty && _orderType == OrderType.catalog
          ? const Center(child: Text('Your selection is empty.'))
          : ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 112),
              children: [
                const CheckoutProgress(currentStep: 2),
                const SizedBox(height: 16),
                if (_deliveryDraftExpired) ...[
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('Saved delivery details expired'),
                      subtitle: Text(
                        'For your privacy, they were cleared. Choose a location and payment method again.',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  _orderType == OrderType.peerToPeer
                      ? 'Home-to-home delivery'
                      : 'Where should we deliver?',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Use your current location, search for a place, or pin it on the map.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                _OrderModeSelector(
                  selected: _orderType,
                  enabled: !_submitting,
                  onChanged: (mode) => setState(() => _orderType = mode),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: switch (_orderType) {
                    OrderType.catalog => Padding(
                      key: const ValueKey(OrderType.catalog),
                      padding: const EdgeInsets.only(top: 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: cart.isEmpty
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Your catalog cart is empty',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Add items from local stores, or switch to Unlisted store or Home-to-home.',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 10),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          Navigator.of(context).maybePop(),
                                      icon: const Icon(
                                        Icons.storefront_outlined,
                                      ),
                                      label: const Text('Browse catalog'),
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Your items',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall,
                                    ),
                                    const SizedBox(height: 8),
                                    for (final item in cart.values) ...[
                                      Text(
                                        '${item.quantity} × ${item.product.name}',
                                      ),
                                      if (item.selectedOptions.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            left: 8,
                                          ),
                                          child: SelectedOptionsView(
                                            options: item.selectedOptions,
                                          ),
                                        ),
                                    ],
                                  ],
                                ),
                        ),
                      ),
                    ),
                    OrderType.externalMerchant => Padding(
                      key: const ValueKey(OrderType.externalMerchant),
                      padding: const EdgeInsets.only(top: 10),
                      child: _ExternalMerchantCard(
                        shopNameController: _shopNameController,
                        pickupInstructionsController:
                            _pickupInstructionsController,
                        externalItemsController: _externalItemsController,
                        budgetController: _declaredValueController,
                      ),
                    ),
                    OrderType.peerToPeer => Padding(
                      key: const ValueKey(OrderType.peerToPeer),
                      padding: const EdgeInsets.only(top: 10),
                      child: _PeerToPeerCard(
                        pickupInstructionsController:
                            _pickupInstructionsController,
                        dropoffInstructionsController:
                            _dropoffInstructionsController,
                        recipientPhoneController: _recipientPhoneController,
                        declaredValueController: _declaredValueController,
                      ),
                    ),
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _addressController,
                  onChanged: _onAddressChanged,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Delivery location',
                    hintText: 'Search an address or neighbourhood',
                    prefixIcon: const Icon(Icons.location_on_outlined),
                    suffixIcon: _loadingSuggestions
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Choose on map',
                            onPressed: _openMapPicker,
                            icon: const Icon(Icons.map_outlined),
                          ),
                  ),
                ),
                if (_loadingLocation) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 6),
                  const Text('Finding your current location...'),
                ],
                if (_locationError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _locationError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      TextButton(
                        onPressed: _loadingLocation || _loadingSuggestions
                            ? null
                            : _retryLocation,
                        child: const Text('Retry location lookup'),
                      ),
                      if (_locationFailureCode == 'location_service_disabled' ||
                          _locationFailureCode == 'location_permission_blocked')
                        TextButton(
                          onPressed: _openLocationSettings,
                          child: Text(
                            _locationFailureCode == 'location_service_disabled'
                                ? 'Open location settings'
                                : 'Open app settings',
                          ),
                        ),
                    ],
                  ),
                ],
                if (_orderType == OrderType.catalog &&
                    _pickupLocationError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _pickupLocationError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  TextButton(
                    onPressed: _loadingPickupLocations
                        ? null
                        : _retryPickupLocations,
                    child: const Text('Retry pickup lookup'),
                  ),
                ],
                if (_suggestions.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.only(top: 6),
                    child: Column(
                      children: [
                        for (final suggestion in _suggestions)
                          ListTile(
                            leading: Icon(
                              suggestion.isLocal
                                  ? Icons.place_outlined
                                  : Icons.location_on_outlined,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            title: Text(
                              suggestion.address,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => _setLocation(suggestion),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _openMapPicker,
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Choose location on map'),
                ),
                if (_location != null) ...[
                  const SizedBox(height: 4),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(
                        _location!.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${_location!.latitude.toStringAsFixed(5)}, '
                        '${_location!.longitude.toStringAsFixed(5)}',
                      ),
                    ),
                  ),
                ],
                if (_orderType == OrderType.catalog &&
                    _loadingPickupLocations) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 4),
                  const Text('Calculating pickup distance...'),
                ],
                if (_orderType == OrderType.catalog &&
                    quote?.hasOutOfZonePickup == true) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Vendor pickup is '
                    '${quote!.pickupDistanceFromCmaKm.toStringAsFixed(1)} km '
                    'from the CMA center, outside the 3 km zone. '
                    'The extra pickup fee is included below.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.tertiary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (_orderType == OrderType.catalog &&
                    quote?.usesFallbackPickup == true) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Some vendors have no saved pickup pin; their distance uses the Lusaka CMA fallback point.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Text(
                  'Payment method',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.payments_outlined,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Your selected mobile money method will pay for goods only. Pay the rider separately, directly at delivery; delivery fees are not charged in the app.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                RadioGroup<CustomerPaymentMethod>(
                  groupValue: _paymentMethod,
                  onChanged: (value) {
                    if (!_submitting && value != null) {
                      setState(() {
                        _paymentMethod = value;
                        _deliveryDraftExpired = false;
                      });
                      _scheduleDeliveryDraftSave();
                    }
                  },
                  child: IgnorePointer(
                    ignoring: _submitting,
                    child: Column(
                      children: [
                        for (final method in CustomerPaymentMethod.values)
                          Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: RadioListTile<CustomerPaymentMethod>(
                              value: method,
                              secondary: Icon(method.icon),
                              title: Text(method.label),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_orderType == OrderType.catalog) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          _PriceLine(
                            label: 'Goods · paid to vendor in app',
                            amount: subtotal,
                          ),
                          const SizedBox(height: 8),
                          if (quote != null) ...[
                            _PriceLine(
                              label: 'Estimated route',
                              amount: quote.estimatedRouteKm,
                              valueText:
                                  '${quote.estimatedRouteKm.toStringAsFixed(1)} km',
                            ),
                            const SizedBox(height: 8),
                            _PriceLine(
                              label: 'Estimated arrival',
                              amount: quote.estimatedEtaMinutes.toDouble(),
                              valueText: '${quote.estimatedEtaMinutes} min',
                            ),
                            const SizedBox(height: 8),
                          ],
                          _PriceLine(
                            label: 'Standard distance delivery',
                            amount: quote?.baseAndDistanceDeliveryFeeZmw ?? 0,
                            isLoading: quote == null,
                          ),
                          if (quote?.hasOutOfZonePickup == true) ...[
                            const SizedBox(height: 8),
                            _PriceLine(
                              label: 'Extra out-of-zone pickup',
                              amount: quote!.outOfZonePickupFeeZmw,
                            ),
                          ],
                          if (quote != null) ...[
                            const Divider(height: 22),
                            _PriceLine(
                              label: 'Rider fee · pay separately outside app',
                              amount: quote.totalDeliveryFeeZmw,
                              isTotal: true,
                            ),
                          ],
                          const Divider(height: 22),
                          _PriceLine(
                            label: 'In-app goods payment',
                            amount: subtotal,
                            isTotal: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
      bottomNavigationBar: cart.isEmpty && _orderType == OrderType.catalog
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
              child: SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: FilledButton(
                  onPressed: _orderType != OrderType.catalog
                      ? () => ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '${_orderType == OrderType.externalMerchant ? 'Unlisted store' : 'Home-to-home'} checkout submission is not yet wired to the backend.',
                            ),
                          ),
                        )
                      : _submitting ||
                            _loadingLocation ||
                            _loadingPickupLocations ||
                            quote == null
                      ? null
                      : () => _continueToMatching(cart),
                  child: _submitting
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        )
                      : Text(
                          switch (_orderType) {
                            OrderType.catalog =>
                              'Pay vendor and request rider · K ${subtotal.toStringAsFixed(2)}',
                            OrderType.externalMerchant =>
                              'Request unlisted store pickup (coming soon)',
                            OrderType.peerToPeer =>
                              'Request home-to-home delivery (coming soon)',
                          },
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                ),
              ),
            ),
    );
  }
}

class _OrderModeSelector extends StatelessWidget {
  const _OrderModeSelector({
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final OrderType selected;
  final bool enabled;
  final ValueChanged<OrderType> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = [
      (OrderType.catalog, 'Catalog', Icons.storefront_outlined),
      (OrderType.externalMerchant, 'Unlisted store', Icons.shopping_bag_outlined),
      (OrderType.peerToPeer, 'Home-to-home', Icons.home_outlined),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (mode, label, icon) in options)
          ChoiceChip(
            avatar: Icon(
              icon,
              size: 18,
              color: selected == mode
                  ? Theme.of(context).colorScheme.onPrimary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            label: Text(label),
            showCheckmark: false,
            selected: selected == mode,
            onSelected: enabled ? (_) => onChanged(mode) : null,
          ),
      ],
    );
  }
}

class _ModeCardHeader extends StatelessWidget {
  const _ModeCardHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: colorScheme.onPrimaryContainer),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModeInfoCallout extends StatelessWidget {
  const _ModeInfoCallout({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class _ExternalMerchantCard extends StatelessWidget {
  const _ExternalMerchantCard({
    required this.shopNameController,
    required this.pickupInstructionsController,
    required this.externalItemsController,
    required this.budgetController,
  });

  final TextEditingController shopNameController;
  final TextEditingController pickupInstructionsController;
  final TextEditingController externalItemsController;
  final TextEditingController budgetController;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ModeCardHeader(
              icon: Icons.shopping_bag_outlined,
              title: 'Unlisted store pickup',
              subtitle: 'Tell us where to shop and what to buy.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: shopNameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Shop name',
                prefixIcon: Icon(Icons.store_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pickupInstructionsController,
              decoration: const InputDecoration(
                labelText: 'Landmark or directions',
                prefixIcon: Icon(Icons.signpost_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: externalItemsController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Items to buy',
                hintText: 'List items, brands, sizes, or quantities',
                alignLabelWithHint: true,
                prefixIcon: Padding(
                  padding: EdgeInsets.only(bottom: 44),
                  child: Icon(Icons.list_alt_outlined),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: budgetController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Estimated budget ceiling',
                prefixText: 'K ',
                prefixIcon: Icon(Icons.account_balance_wallet_outlined),
              ),
            ),
            const SizedBox(height: 14),
            const _ModeInfoCallout(
              icon: Icons.receipt_long_outlined,
              message:
                  'Your rider pins the store and uploads a geo-tagged receipt photo before final escrow reconciliation.',
            ),
          ],
        ),
      ),
    );
  }
}

class _PeerToPeerCard extends StatelessWidget {
  const _PeerToPeerCard({
    required this.pickupInstructionsController,
    required this.dropoffInstructionsController,
    required this.recipientPhoneController,
    required this.declaredValueController,
  });

  final TextEditingController pickupInstructionsController;
  final TextEditingController dropoffInstructionsController;
  final TextEditingController recipientPhoneController;
  final TextEditingController declaredValueController;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ModeCardHeader(
              icon: Icons.home_outlined,
              title: 'Home-to-home delivery',
              subtitle: 'Send a parcel directly between two locations.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: pickupInstructionsController,
              decoration: const InputDecoration(
                labelText: 'Pickup compound / plot & directions',
                prefixIcon: Icon(Icons.trip_origin_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: dropoffInstructionsController,
              decoration: const InputDecoration(
                labelText: 'Drop-off instructions',
                prefixIcon: Icon(Icons.flag_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: recipientPhoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Recipient phone number',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: declaredValueController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Declared parcel value',
                prefixText: 'K ',
                prefixIcon: Icon(Icons.shield_outlined),
              ),
            ),
            const SizedBox(height: 14),
            const _ModeInfoCallout(
              icon: Icons.verified_user_outlined,
              message:
                  'Includes geo-tagged pickup photo plus drop-off photo or a 4-digit handoff code. A wait-and-return path applies if the recipient is unreachable.',
            ),
          ],
        ),
      ),
    );
  }
}

class _PriceLine extends StatelessWidget {
  const _PriceLine({
    required this.label,
    required this.amount,
    this.isTotal = false,
    this.isLoading = false,
    this.valueText,
  });

  final String label;
  final double amount;
  final bool isTotal;
  final bool isLoading;
  final String? valueText;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final labelStyle = isTotal ? textTheme.titleMedium : textTheme.bodyMedium;
    final valueStyle = isTotal
        ? textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          )
        : textTheme.titleSmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label, style: labelStyle)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            isLoading ? '—' : valueText ?? 'K ${amount.toStringAsFixed(2)}',
            style: valueStyle,
            textAlign: TextAlign.end,
          ),
        ),
      ],
    );
  }
}
