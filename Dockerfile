FROM node:lts-alpine AS builder

WORKDIR /app

# Copy and install dependencies first to leverage Docker layer caching
COPY package*.json ./
# Use npm ci for deterministic builds. Install all dependencies including dev
# as they are typically needed for the build process.
RUN npm ci --prefer-offline --no-progress && npm cache clean --force

# Copy the rest of the application code
COPY . .

# Environment variable to disable Next.js telemetry during build (good practice)
ENV NEXT_TELEMETRY_DISABLED 1

# Build the application
# For Create React App, Vite, etc., `npm run build` outputs to `build` or `dist`.
# For Next.js, `npm run build` generates `.next/standalone` if `output: 'standalone'` is configured in `next.config.js`.
RUN npm run build


# --- Production Stage for React SPA (Nginx) ---
# To build this stage: docker build -t my-react-spa --target react-spa-nginx .
FROM nginx:stable-alpine AS react-spa-nginx

# Remove default Nginx config to replace with our own
RUN rm -rf /etc/nginx/conf.d/*

# Copy built React app files from the builder stage
# Adjust `/app/build` to `/app/dist` if your project uses Vite or another bundler
COPY --from=builder /app/build /usr/share/nginx/html

# Create Nginx configuration for a Single Page Application
# This config serves index.html for all routes not found, crucial for SPAs
RUN echo 'server { \
    listen 80; \
    server_name localhost; \
    root /usr/share/nginx/html; \
    index index.html index.htm; \
    location / { \
        try_files $uri $uri/ /index.html; \
    } \
    error_page 500 502 503 504 /50x.html; \
    location = /50x.html { \
        root /usr/share/nginx/html; \
    } \
}' > /etc/nginx/conf.d/default.conf

# Set proper permissions and non-root user
# Nginx stable-alpine typically runs worker processes as 'nginx' user (UID 101).
# Ensure the web root is owned and readable by this user for least privilege.
RUN chown -R nginx:nginx /usr/share/nginx/html
USER nginx

# Expose port 80
EXPOSE 80

# Start Nginx
CMD ["nginx", "-g", "daemon off;"]


# --- Production Stage for Next.js Application (Standalone) ---
# To build this stage: docker build -t my-nextjs-app --target nextjs-standalone .
FROM node:lts-alpine AS nextjs-standalone

# Set environment to production and define the port
ENV NODE_ENV production
ENV PORT 3000

WORKDIR /app

# Create a non-root user and group with a specific UID/GID for consistency
RUN addgroup --system --gid 1000 nodejs \
    && adduser --system --uid 1000 --ingroup nodejs nodejs

# Copy the standalone output from the builder stage
# Ensure your next.config.js has `output: 'standalone'` for this to work correctly.
# This copies the `server.js` file and its required `node_modules` into the root.
COPY --from=builder /app/.next/standalone ./
# Copy public assets (e.g., images in `public` folder)
COPY --from=builder /app/public ./public
# Copy the `.next/static` folder containing compiled client-side assets
COPY --from=builder /app/.next/static ./.next/static

# Set ownership to the non-root user
RUN chown -R nodejs:nodejs /app
USER nodejs

# Expose the Next.js application port
EXPOSE 3000

# Start the Next.js server
CMD ["node", "server.js"]