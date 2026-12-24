// Where the visitor is, and how they pay there.
//
// Firebase Hosting works out the country from the internet address and serves
// `region.json` from `regions/ALL_{country}`, or the one beside this file when
// that country has none. It is only a first choice: people travel, so the page
// always offers the other way too.

// The first one that is switched on is used.
const ORDER = {
  kenya: ['mpesa', 'paystack', 'stripe'],
  // M-Pesa there is run by Vodacom. Safaricom can't send a prompt to its numbers,
  // so it needs its own agreement and code. Until then they pay by card.
  tanzania: ['paystack', 'stripe', 'mpesa'],
  africa: ['paystack', 'stripe', 'mpesa'],
  world: ['stripe', 'paystack', 'mpesa'],
};

export async function findRegion() {
  try {
    const { region } = await (await fetch('region.json', { cache: 'no-store' })).json();
    if (Object.hasOwn(ORDER, region)) return region;
  } catch { /* Most instructors are in Kenya. */ }
  return 'kenya';
}

/**
 * The way to pay, and the other way to offer beside it, if any. `on` is what is
 * switched on. `wanted` is what the person chose instead of the region's.
 */
export function chooseMethod(region, on, wanted) {
  const order = ORDER[region].filter((method) => on.includes(method));
  const method = order.includes(wanted) ? wanted : order[0];
  // Two kinds of card page would only be confusing.
  const other = order.find((m) => (m === 'mpesa') !== (method === 'mpesa'));
  return { method, other };
}
