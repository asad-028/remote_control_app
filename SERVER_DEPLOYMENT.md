# Server Deployment Guide

This guide explains how to upload and deploy your Flutter web app to various server types.

## 📦 Build Output Location

Your Flutter release build is located in:
```
build/web/
```

This directory contains all the files you need to upload to your server.

---

## 🚀 Deployment Options

### Option 1: Firebase Hosting (Recommended for Quick Setup)

Firebase Hosting provides free SSL, CDN, and easy deployment.

#### Prerequisites
- Firebase CLI installed: `npm install -g firebase-tools`
- Firebase account and project set up

#### Steps

1. **Login to Firebase:**
   ```bash
   firebase login
   ```

2. **Initialize Firebase (if not already done):**
   ```bash
   firebase init hosting
   ```
   - Select your Firebase project
   - Set public directory to: `build/web`
   - Configure as single-page app: Yes
   - Set up automatic builds: No (or Yes if using CI/CD)

3. **Deploy:**
   ```bash
   flutter build web --release
   firebase deploy --only hosting
   ```

4. **Your app will be live at:**
   - `https://YOUR-PROJECT-ID.web.app`
   - `https://YOUR-PROJECT-ID.firebaseapp.com`

#### Custom Domain Setup
- Go to Firebase Console → Hosting → Add custom domain
- Follow DNS configuration instructions
- Wait for SSL certificate provisioning (usually 24-48 hours)

---

### Option 2: Traditional Web Server (Apache/Nginx)

#### For Apache Server

1. **Upload Files:**
   ```bash
   # Using SCP
   scp -r build/web/* user@your-server.com:/var/www/html/
   
   # Or using SFTP/FTP client
   # Upload all contents of build/web/ to your web root directory
   ```

2. **Create/Update .htaccess file** (for SPA routing):
   ```apache
   <IfModule mod_rewrite.c>
     RewriteEngine On
     RewriteBase /
     RewriteRule ^index\.html$ - [L]
     RewriteCond %{REQUEST_FILENAME} !-f
     RewriteCond %{REQUEST_FILENAME} !-d
     RewriteRule . /index.html [L]
   </IfModule>
   
   # Enable compression
   <IfModule mod_deflate.c>
     AddOutputFilterByType DEFLATE text/html text/plain text/xml text/css text/javascript application/javascript application/json
   </IfModule>
   
   # Cache static assets
   <IfModule mod_expires.c>
     ExpiresActive On
     ExpiresByType image/png "access plus 1 year"
     ExpiresByType image/jpg "access plus 1 year"
     ExpiresByType image/jpeg "access plus 1 year"
     ExpiresByType image/gif "access plus 1 year"
     ExpiresByType image/ico "access plus 1 year"
     ExpiresByType image/icon "access plus 1 year"
     ExpiresByType text/css "access plus 1 month"
     ExpiresByType application/javascript "access plus 1 month"
     ExpiresByType text/javascript "access plus 1 month"
   </IfModule>
   ```

3. **Set Permissions:**
   ```bash
   chmod -R 755 /var/www/html/
   chown -R www-data:www-data /var/www/html/
   ```

#### For Nginx Server

1. **Upload Files:**
   ```bash
   scp -r build/web/* user@your-server.com:/usr/share/nginx/html/
   ```

2. **Configure Nginx** (`/etc/nginx/sites-available/default` or your site config):
   ```nginx
   server {
       listen 80;
       server_name your-domain.com;
       root /usr/share/nginx/html;
       index index.html;
       
       # Gzip compression
       gzip on;
       gzip_vary on;
       gzip_min_length 1024;
       gzip_types text/plain text/css text/xml text/javascript 
                  application/x-javascript application/xml+rss 
                  application/javascript application/json;
       
       # Cache static assets
       location ~* \.(jpg|jpeg|png|gif|ico|css|js|woff|woff2|ttf|svg)$ {
           expires 1y;
           add_header Cache-Control "public, immutable";
       }
       
       # SPA routing - serve index.html for all routes
       location / {
           try_files $uri $uri/ /index.html;
       }
       
       # Security headers
       add_header X-Frame-Options "SAMEORIGIN" always;
       add_header X-Content-Type-Options "nosniff" always;
       add_header X-XSS-Protection "1; mode=block" always;
   }
   ```

3. **Test and Reload Nginx:**
   ```bash
   sudo nginx -t
   sudo systemctl reload nginx
   ```

4. **Set Permissions:**
   ```bash
   chmod -R 755 /usr/share/nginx/html/
   chown -R nginx:nginx /usr/share/nginx/html/
   ```

---

### Option 3: Cloud Storage + CDN (AWS S3, Google Cloud Storage, Azure)

#### AWS S3 + CloudFront

1. **Create S3 Bucket:**
   - Go to AWS Console → S3
   - Create bucket with public read access
   - Enable static website hosting

2. **Upload Files:**
   ```bash
   # Install AWS CLI first: pip install awscli
   aws s3 sync build/web/ s3://your-bucket-name/ --delete
   ```

3. **Set Bucket Policy** (for public access):
   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Sid": "PublicReadGetObject",
         "Effect": "Allow",
         "Principal": "*",
         "Action": "s3:GetObject",
         "Resource": "arn:aws:s3:::your-bucket-name/*"
       }
     ]
   }
   ```

4. **Configure CloudFront** (optional, for CDN):
   - Create CloudFront distribution
   - Set origin to your S3 bucket
   - Configure custom domain and SSL certificate

#### Google Cloud Storage

1. **Create Bucket:**
   ```bash
   gsutil mb gs://your-bucket-name
   gsutil web set -m index.html -e index.html gs://your-bucket-name
   ```

2. **Upload Files:**
   ```bash
   gsutil -m rsync -r build/web/ gs://your-bucket-name/
   ```

3. **Make Public:**
   ```bash
   gsutil iam ch allUsers:objectViewer gs://your-bucket-name
   ```

---

### Option 4: GitHub Pages

1. **Build with Base Href:**
   ```bash
   flutter build web --release --base-href "/repository-name/"
   ```

2. **Copy build output to gh-pages branch:**
   ```bash
   git checkout --orphan gh-pages
   git rm -rf .
   cp -r build/web/* .
   git add .
   git commit -m "Deploy to GitHub Pages"
   git push origin gh-pages
   ```

3. **Enable GitHub Pages:**
   - Go to repository Settings → Pages
   - Select source: `gh-pages` branch
   - Your app will be at: `https://username.github.io/repository-name/`

---

### Option 5: Vercel/Netlify (Serverless)

#### Vercel

1. **Install Vercel CLI:**
   ```bash
   npm i -g vercel
   ```

2. **Deploy:**
   ```bash
   cd build/web
   vercel
   ```

3. **Or connect GitHub repository:**
   - Go to vercel.com
   - Import your repository
   - Set build command: `flutter build web --release`
   - Set output directory: `build/web`

#### Netlify

1. **Install Netlify CLI:**
   ```bash
   npm install -g netlify-cli
   ```

2. **Deploy:**
   ```bash
   netlify deploy --prod --dir=build/web
   ```

3. **Or use Netlify UI:**
   - Drag and drop `build/web` folder to netlify.com
   - Or connect GitHub for continuous deployment

---

## 🔧 Important Configuration Notes

### Base Href Configuration

If deploying to a subdirectory (e.g., `/app/`), build with:
```bash
flutter build web --release --base-href "/app/"
```

### Environment Variables

If your app uses environment variables:
1. Create a `.env` file or configure in your hosting platform
2. For Flutter web, you may need to use `--dart-define` flags:
   ```bash
   flutter build web --release --dart-define=API_KEY=your_key
   ```

### CORS Configuration

If your app makes API calls, ensure your server allows CORS:
- **Nginx:** Add headers in server block
- **Apache:** Configure in `.htaccess` or `httpd.conf`
- **Firebase:** Configure in `firebase.json`

---

## 📋 Pre-Deployment Checklist

- [ ] Build completed successfully: `flutter build web --release`
- [ ] Test the build locally: `cd build/web && python3 -m http.server 8000`
- [ ] Verify all assets load correctly
- [ ] Check console for any errors
- [ ] Ensure API endpoints are accessible
- [ ] Configure SSL/HTTPS (required for WebRTC)
- [ ] Set up proper caching headers
- [ ] Configure SPA routing (if needed)
- [ ] Test on mobile devices
- [ ] Verify WebRTC connections work

---

## 🐛 Troubleshooting

### 404 Errors on Refresh
- **Problem:** Direct URL access returns 404
- **Solution:** Configure server to serve `index.html` for all routes (see SPA routing configs above)

### Assets Not Loading
- **Problem:** Images/icons not displaying
- **Solution:** Check base href configuration and ensure paths are correct

### WebRTC Not Working
- **Problem:** Peer connections fail
- **Solution:** 
  - Ensure HTTPS is enabled (WebRTC requires secure context)
  - Check firewall/security group settings
  - Verify STUN/TURN server configuration

### CORS Errors
- **Problem:** API calls blocked by browser
- **Solution:** Configure CORS headers on your server or API backend

---

## 📞 Support

For issues specific to:
- **Flutter:** Check [Flutter Web Documentation](https://docs.flutter.dev/deployment/web)
- **Firebase:** Check [Firebase Hosting Docs](https://firebase.google.com/docs/hosting)
- **Nginx:** Check [Nginx Documentation](https://nginx.org/en/docs/)
- **Apache:** Check [Apache Documentation](https://httpd.apache.org/docs/)

---

## 🎯 Quick Reference Commands

```bash
# Build for production
flutter build web --release

# Build with custom base href
flutter build web --release --base-href "/your-path/"

# Test build locally
cd build/web && python3 -m http.server 8000

# Deploy to Firebase
firebase deploy --only hosting

# Upload via SCP
scp -r build/web/* user@server:/var/www/html/

# Upload to S3
aws s3 sync build/web/ s3://bucket-name/ --delete
```

---

**Last Updated:** $(date)
**Build Location:** `build/web/`
**Build Status:** ✅ Release build completed successfully
