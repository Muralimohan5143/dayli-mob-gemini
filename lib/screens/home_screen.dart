import 'package:flutter/material.dart';

class TabDashboard extends StatefulWidget {
  const TabDashboard({super.key});
  @override
  State<TabDashboard> createState() => _TabDashboardState();
}

class _TabDashboardState extends State<TabDashboard> {
  final _pageCtrl = PageController(viewportFraction: 0.9);
  int _page = 0;

  // Mock data — wire these to real APIs later
  final String _zoneName = 'Nandyal Checkpost';
  final List<_BannerOffer> _offers = const [
    _BannerOffer(
      title: 'Milk @ 6AM',
      subtitle: 'Fresh & chilled daily',
      icon: Icons.local_drink,
    ),
    _BannerOffer(
      title: 'Veggies Saver',
      subtitle: 'Zone-only prices',
      icon: Icons.eco,
    ),
    _BannerOffer(
      title: 'Puja Essentials',
      subtitle: 'Camphor • Oils • Kumkuma',
      icon: Icons.temple_hindu,
    ),
  ];

  final List<_QuickAction> _quick = const [
    _QuickAction('Order Milk', Icons.local_drink),
    _QuickAction('Deals', Icons.local_offer),
    _QuickAction('Subscribe', Icons.repeat),
    _QuickAction('Track', Icons.route),
    _QuickAction('Wallet', Icons.account_balance_wallet),
    _QuickAction('Support', Icons.support_agent),
  ];

  final List<_QuickItem> _quickItems = const [
    _QuickItem('Cow Milk 1L', '₹58', Icons.local_drink),
    _QuickItem('Curd 500g', '₹35', Icons.icecream),
    _QuickItem('Camphor Tabs', '₹129', Icons.flare),
    _QuickItem('Sesame Oil 1L', '₹299', Icons.oil_barrel),
  ];

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _DayliColors();
    return Scaffold(
      backgroundColor: colors.ivory,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: colors.ivory,
        foregroundColor: colors.ink,
        title: const Text(
          'Dayli',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.notifications_none),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _HeaderSearch(colors: colors)),
          SliverToBoxAdapter(
            child: _ZoneCard(zoneName: _zoneName, colors: colors),
          ),
          SliverToBoxAdapter(child: const SizedBox(height: 8)),
          SliverToBoxAdapter(child: _carousel(colors)),
          SliverToBoxAdapter(child: const SizedBox(height: 8)),
          SliverToBoxAdapter(
            child: _QuickActionsGrid(items: _quick, colors: colors),
          ),
          SliverToBoxAdapter(child: const SizedBox(height: 4)),
          SliverToBoxAdapter(
            child: _SectionTitle('Quick order', onViewAll: () {}),
          ),
          SliverToBoxAdapter(
            child: _QuickOrderStrip(items: _quickItems, colors: colors),
          ),
          SliverToBoxAdapter(child: const SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _carousel(_DayliColors colors) {
    return Column(
      children: [
        SizedBox(
          height: 140,
          child: PageView.builder(
            controller: _pageCtrl,
            itemCount: _offers.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) {
              final o = _offers[i];
              return AnimatedBuilder(
                animation: _pageCtrl,
                builder: (_, child) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: child!,
                ),
                child: _OfferBanner(offer: o, colors: colors),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(_offers.length, (i) {
            final active = _page == i;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              height: 6,
              width: active ? 18 : 6,
              decoration: BoxDecoration(
                color: active ? colors.orange : colors.orange.withOpacity(0.25),
                borderRadius: BorderRadius.circular(6),
              ),
            );
          }),
        ),
      ],
    );
  }
}

/* ---------- Sections ---------- */

class _HeaderSearch extends StatelessWidget {
  const _HeaderSearch({required this.colors});
  final _DayliColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: TextField(
        readOnly: true,
        onTap: () {}, // TODO: open search
        decoration: InputDecoration(
          hintText: 'Search milk, veggies, puja items…',
          prefixIcon: const Icon(Icons.search),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colors.stroke),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colors.stroke),
          ),
        ),
      ),
    );
  }
}

class _ZoneCard extends StatelessWidget {
  const _ZoneCard({required this.zoneName, required this.colors});
  final String zoneName;
  final _DayliColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: colors.wheat,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.stroke),
        ),
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.all(10),
              child: Icon(Icons.place, color: colors.orange),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Delivering to: $zoneName',
                style: TextStyle(
                  color: colors.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () {}, // TODO: change zone
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfferBanner extends StatelessWidget {
  const _OfferBanner({required this.offer, required this.colors});
  final _BannerOffer offer;
  final _DayliColors colors;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.peach,
      elevation: 0,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [colors.peach, Colors.white],
          ),
          border: Border.all(color: colors.stroke),
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(offer.icon, size: 42, color: colors.orange),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offer.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    offer.subtitle,
                    maxLines: 2,
                    style: TextStyle(color: colors.ink.withOpacity(0.8)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.orange,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {}, // TODO: CTA
              child: const Text('View'),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid({required this.items, required this.colors});
  final List<_QuickAction> items;
  final _DayliColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        shrinkWrap: true,
        itemCount: items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisExtent: 92,
        ),
        itemBuilder: (_, i) => _QuickActionTile(item: items[i], colors: colors),
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.item, required this.colors});
  final _QuickAction item;
  final _DayliColors colors;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {}, // TODO
      borderRadius: BorderRadius.circular(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            height: 50,
            width: 50,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: colors.stroke),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  blurRadius: 10,
                  color: Colors.black.withOpacity(0.04),
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(item.icon, color: colors.orange),
          ),
          const SizedBox(height: 8),
          Text(
            item.label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.ink),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.onViewAll});
  final String title;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          if (onViewAll != null)
            TextButton(onPressed: onViewAll, child: const Text('View all')),
        ],
      ),
    );
  }
}

class _QuickOrderStrip extends StatelessWidget {
  const _QuickOrderStrip({required this.items, required this.colors});
  final List<_QuickItem> items;
  final _DayliColors colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 120,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final it = items[i];
          return Container(
            width: 180,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.stroke),
            ),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  height: 48,
                  width: 48,
                  decoration: BoxDecoration(
                    color: colors.wheat,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(it.icon, color: colors.orange),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        it.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        it.price,
                        style: TextStyle(color: colors.ink.withOpacity(0.8)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {}, // TODO: add to cart / quick order
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.orange,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Add',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/* ---------- Theme helpers & models ---------- */

class _DayliColors {
  // Brand-aligned palette
  final Color ivory = const Color(0xFFFAF8F4);
  final Color wheat = const Color(0xFFFFF1E6);
  final Color peach = const Color(0xFFFFE7D7);
  final Color orange = const Color(0xFFFF7A1A);
  final Color ink = const Color(0xFF313131);
  final Color stroke = const Color(0xFFE9E2D9);
}

class _BannerOffer {
  final String title;
  final String subtitle;
  final IconData icon;
  const _BannerOffer({
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

class _QuickAction {
  final String label;
  final IconData icon;
  const _QuickAction(this.label, this.icon);
}

class _QuickItem {
  final String title;
  final String price;
  final IconData icon;
  const _QuickItem(this.title, this.price, this.icon);
}
