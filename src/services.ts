export type Service = {
  id: string;
  name: string;
  durationMinutes: number;
  price: number;
  active: boolean;
};

export const services: readonly Service[] = [
  {
    id: "s1",
    name: "Haircut",
    durationMinutes: 90,
    price: 150000,
    active: true,
  },
  {
    id: "s2",
    name: "Beard Trim",
    durationMinutes: 30,
    price: 75000,
    active: true,
  },
  {
    id: "s3",
    name: "Hair Coloring",
    durationMinutes: 120,
    price: 350000,
    active: true,
  },
  {
    id: "s4",
    name: "Scalp Treatment",
    durationMinutes: 45,
    price: 120000,
    active: false,
  },
];

export function getActiveServices(): Service[] {
  return services.filter((s) => s.active);
}

export function getActiveServiceById(serviceId: string): Service | undefined {
  return services.find((s) => s.active && s.id === serviceId);
}
