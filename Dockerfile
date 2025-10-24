# Stage 1: Builder - Build the React application
FROM node:18-alpine AS builder

# Set the working directory inside the container
WORKDIR /app

# Copy package.json and package-lock.json to leverage Docker cache
# These files define project dependencies
COPY package.json package-lock.json ./

# Install project dependencies
# 'npm ci' ensures a clean install of exact versions from package-lock.json, suitable for CI/CD and production
RUN npm ci

# Copy the rest of the application source code
COPY . .

# Build the React application for production
# This command assumes a 'build' script is defined in package.json
# and that it outputs static assets to a 'build' directory.
RUN npm run build

# Stage 2: Production Runner - Serve the built application with Nginx
FROM nginx:stable-alpine AS production-runner

# Remove the default Nginx configuration file
# We will provide our own configuration tailored for a React SPA
RUN rm /etc/nginx/conf.d/default.conf

# Copy the custom Nginx configuration file into the container
# This file (nginx.conf) must be placed in the same directory as the Dockerfile.
# It should include configurations for serving static files and handling SPA routing.
COPY nginx.conf /etc/nginx/conf.d/

# Copy the built React application files from the 'builder' stage
# These files are placed into Nginx's default web root directory.
COPY --from=builder /app/build /usr/share/nginx/html

# Expose port 80 to allow incoming connections to the Nginx server
EXPOSE 80

# Security and Permissions:
# The nginx:stable-alpine image is configured by default to run Nginx worker processes
# as a non-root user named 'nginx' (UID 101). The master process may run as root
# to bind to privileged ports (like 80), but worker processes handle all requests
# and run as non-root. This is a standard and secure pattern.
# The static files copied to /usr/share/nginx/html will be owned by root,
# but Nginx (running as 'nginx' user) only requires read access to serve them,
# which is typically granted by default file permissions.
# No explicit 'USER' instruction is needed as the base image manages this effectively.

# Nginx is started by the base image's default CMD: `nginx -g "daemon off;"`
# This command runs Nginx in the foreground, suitable for Docker containers.