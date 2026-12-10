import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Society One Admin",
  description: "Society member and invitation management",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="gu"><body>{children}</body></html>;
}
