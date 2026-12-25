import Link from "next/link";
import { chipClass } from "@/components/ui";

const TABS = [
  { href: "/desk", label: "Board" },
  { href: "/desk/prices", label: "Prices" },
  { href: "/desk/sims", label: "Simulations" }
] as const;

/** The desk's three screens: what to follow, what it costs, and the games behind the numbers. */
export function DeskTabs({ current }: { current: (typeof TABS)[number]["href"] }) {
  return (
    <nav aria-label="Desk" data-desk-tabs>
      <ul className="flex flex-wrap gap-snug">
        {TABS.map((t) => (
          <li key={t.href}>
            <Link href={t.href} aria-current={t.href === current ? "page" : undefined} className={chipClass(t.href === current)}>
              {t.label}
            </Link>
          </li>
        ))}
      </ul>
    </nav>
  );
}
