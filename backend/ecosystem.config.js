// PM2 Cluster Mode — zero-downtime multi-core load balancing on single/multi-VM hosts
// Usage: pm2 start ecosystem.config.js --env production && pm2 reload ecosystem.config.js
module.exports = {
  apps: [
    {
      name: 'fintools-indas116-api',
      script: './dist/server.js',
      exec_mode: 'cluster',
      instances: process.env.PM2_INSTANCES || 'max',
      max_memory_restart: '900M',
      kill_timeout: 10000,
      listen_timeout: 8000,
      wait_ready: false,
      env_production: {
        NODE_ENV: 'production',
        PORT: 3000,
        SHUTDOWN_DRAIN_MS: '2000',
        NODE_OPTIONS: '--max-old-space-size=1024',
      },
    },
  ],
};
