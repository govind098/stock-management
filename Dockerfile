# Dockerfile for a production-ready React SPA served by Nginx

# --- Stage 1: Builder ---
FROM node:20-alpine AS builder

# Set the working directory inside the container
WORKDIR /app

# Copy package.json and package-lock.json first to leverage Docker's build cache
# This means npm dependencies will only be reinstalled if these files change.
COPY package.json ./
COPY package-lock.json ./

# Install production dependencies (and dev dependencies if needed for build)
# `npm ci` ensures exact versions from package-lock.json for consistent builds.
# `--prefer-offline` uses cache if available, `--no-audit` skips security audit.
RUN npm ci --prefer-offline --no-audit --loglevel=error

# Copy the rest of the application source code
COPY . .

# Build the React application
# This command assumes your project uses 'npm run build' to generate static files
# and outputs them to a 'build' directory. Adjust if your project differs (e.g., 'dist' for Vite).
RUN npm run build

# --- Stage 2: Production Nginx Server ---
FROM nginx:stable-alpine AS runner

# Create a non-root user and group for security best practices.
# `appuser` with UID 1001 and `appgroup` with GID 1001.
# Also, create and set permissions for Nginx's cache and log directories,
# ensuring `appuser` has write access.
RUN addgroup -g 1001 appgroup && \
    adduser -u 1001 -G appgroup -D appuser && \
    mkdir -p /var/cache/nginx /var/log/nginx && \
    chown -R appuser:appgroup /var/cache/nginx /var/log/nginx && \
    chmod -R 755 /var/cache/nginx /var/log/nginx

# Remove Nginx's default configuration file
RUN rm /etc/nginx/conf.d/default.conf

# Create a custom Nginx configuration directly in the Dockerfile.
# This configuration:
# - Sets the worker process user to `appuser` for security.
# - Configures server block to listen on port 80.
# - Sets the document root to `/usr/share/nginx/html`.
# - Includes `try_files` for single-page application (SPA) routing,
#   redirecting all unmatched requests to `index.html`.
# - Enables gzip compression for better performance.
RUN printf "user appuser;\n" > /etc/nginx/conf.d/default.conf && \
    printf "worker_processes  auto;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "error_log  /var/log/nginx/error.log warn;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "pid        /var/run/nginx.pid;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "events {\n    worker_connections  1024;\n}\n" >> /etc/nginx/conf.d/default.conf && \
    printf "http {\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    include       /etc/nginx/mime.types;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    default_type  application/octet-stream;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    log_format  main  '\\\$remote_addr - \\\$remote_user [\\\$time_local] \"\\\$request\" ' \\\n" >> /etc/nginx/conf.d/default.conf && \
    printf "                      '\\\$status \\\$body_bytes_sent \"\\\$http_referer\" ' \\\n" >> /etc/nginx/conf.d/default.conf && \
    printf "                      '\"\\\$http_user_agent\" \"\\\$http_x_forwarded_for\"';\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    access_log  /var/log/nginx/access.log  main;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    sendfile        on;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    keepalive_timeout  65;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    gzip  on;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    gzip_comp_level 5;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    gzip_min_length 256;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    gzip_types application/javascript application/json application/xml text/css text/javascript text/plain text/xml image/x-icon image/svg+xml;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    server {\n" >> /etc/nginx/conf.d/default.conf && \
    printf "        listen 80;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "        server_name  localhost;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "        root   /usr/share/nginx/html;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "        index  index.html index.htm;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "        location / {\n" >> /etc/nginx/conf.d/default.conf && \
    printf "            try_files \\\$uri \\\$uri/ /index.html;\n" >> /etc/nginx/conf.d/default.conf && \
    printf "        }\n" >> /etc/nginx/conf.d/default.conf && \
    printf "    }\n" >> /etc/nginx/conf.d/default.conf && \
    printf "}\n" >> /etc/nginx/conf.d/default.conf

# Copy the built React application files from the builder stage
# to Nginx's default web root.
COPY --from=builder /app/build /usr/share/nginx/html

# Set ownership and permissions for the web root.
# Files are owned by root, but are readable by all (including `appuser`),
# which is sufficient for Nginx worker processes running as `appuser` to serve them.
RUN chown -R root:root /usr/share/nginx/html && \
    chmod -R 755 /usr/share/nginx/html

# Expose port 80 to the host machine
EXPOSE 80

# The default ENTRYPOINT of `nginx:stable-alpine` is `nginx -g 'daemon off;'`.
# This correctly starts Nginx in the foreground.
# The Nginx master process will run as root to bind to port 80,
# then worker processes will run as `appuser` (as configured in `nginx.conf`).
# No `CMD` or `ENTRYPOINT` override is needed here.