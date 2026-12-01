// Keep the persisted route identifier compatible with existing desktop settings.
export function routeDisplayName(name: string): string {
  if (name === 'default') return '思源湖';
  if (name === 'south_stadium') return '南区体育场';
  return name;
}
