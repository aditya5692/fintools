# Stage 1: Build the Flutter Web App
FROM ubuntu:22.04 AS flutter-builder

# Install dependencies for Flutter
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y curl git wget unzip zip xz-utils ca-certificates libgconf-2-4 gdb libstdc++6 libglu1-mesa fonts-droid-fallback python3
RUN apt-get clean

# Clone the flutter repo
RUN git clone https://github.com/flutter/flutter.git -b stable /usr/local/flutter

# Set flutter path
ENV PATH="/usr/local/flutter/bin:/usr/local/flutter/bin/cache/dart-sdk/bin:${PATH}"
ENV TAR_OPTIONS="--no-same-owner"

# Copy the frontend code and build it
WORKDIR /app/frontend
COPY frontend/ .
RUN flutter config --enable-web
RUN flutter pub get
RUN flutter build web --release

# Stage 2: Build the Node Backend
FROM node:20 AS node-builder
WORKDIR /app/backend
COPY backend/package*.json ./
# Include prisma folder early for generation
COPY backend/prisma/ ./prisma/
RUN npm install

COPY backend/ ./
RUN chmod -R +x ./node_modules/.bin && npm run build

# Stage 3: Prepare the final production image
FROM node:20
WORKDIR /app

# Copy the backend code and dependencies
COPY --from=node-builder /app/backend/dist ./dist
COPY --from=node-builder /app/backend/node_modules ./node_modules
COPY --from=node-builder /app/backend/package*.json ./
COPY --from=node-builder /app/backend/prisma ./prisma

# Copy the frontend built web files to the public folder where Fastify static serves them
COPY --from=flutter-builder /app/frontend/build/web ./public

# Setup environment
ENV PORT=3000
ENV NODE_ENV=production

# Expose port 3000
EXPOSE 3000

# Start server
CMD ["sh", "-c", "if [ -n \"$DATABASE_URL\" ]; then npx prisma db push --skip-generate || echo 'Warning: prisma db push failed, starting server anyway'; else echo 'Warning: DATABASE_URL not set, skipping prisma db push'; fi && npm start"]
