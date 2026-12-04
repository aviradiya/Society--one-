/** @type {import('next').NextConfig} */
// The admin panel is a single client-side page, so it is exported as static files
// and served by Render's free static hosting (see render.yaml).
const nextConfig = { output: "export", images: { unoptimized: true } };
export default nextConfig;
