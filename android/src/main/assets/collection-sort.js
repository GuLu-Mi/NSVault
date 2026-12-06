// Synced records can arrive in a different order on each device.
export function compareCopies(a, b, field, direction, collator, legacyOrder) {
  let order = 0;
  switch (field) {
    case 'added': {
      if ((a.createdAt == null) !== (b.createdAt == null)) return direction * (a.createdAt == null ? -1 : 1);
      order = a.createdAt == null
        ? (legacyOrder?.get(a.id) ?? 0) - (legacyOrder?.get(b.id) ?? 0)
        : Math.round(a.createdAt) - Math.round(b.createdAt);
      break;
    }
    case 'price': {
      if (Boolean(a.paid) !== Boolean(b.paid)) return a.paid ? -1 : 1;
      if (a.paid && b.paid) {
        const [leftCurrency, leftPrice] = a.paid.split(' ');
        const [rightCurrency, rightPrice] = b.paid.split(' ');
        if (leftCurrency !== rightCurrency) return leftCurrency < rightCurrency ? -1 : 1;
        order = Number(leftPrice) - Number(rightPrice);
      }
      break;
    }
    case 'purchased':
      if (Boolean(a.acquired) !== Boolean(b.acquired)) return a.acquired ? -1 : 1;
      if (a.acquired !== b.acquired && a.acquired && b.acquired) order = a.acquired < b.acquired ? -1 : 1;
      break;
    case 'name':
      order = collator.compare(a.title, b.title);
      break;
  }
  if (order) return direction * order;
  const left = a.id.toUpperCase(), right = b.id.toUpperCase();
  const sameValueOrder = left < right ? -1 : left > right ? 1 : 0;
  return field === 'added' ? direction * sameValueOrder : sameValueOrder;
}
