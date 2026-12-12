import type { NextConfig } from "next";

const nextConfig: NextConfig = {
    // Self-contained server for the EC2 container (frontend/Dockerfile); Vercel ignores it.
    output: "standalone",
    reactCompiler: true,
    images: {
        // Next 16 whitelists quality values; 75 alone visibly bands the hero's
        // sky gradient, so 92 is allowed for photographic art direction.
        qualities: [75, 92],
    },
    experimental: {
        // Cached production compilations have reused the retired global stylesheet.
        turbopackFileSystemCacheForBuild: false,
    },
};

export default nextConfig;
