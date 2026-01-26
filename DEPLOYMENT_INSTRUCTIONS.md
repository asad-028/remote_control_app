# Custom Domain Deployment Instructions

## Current Status
✅ App built with base href: `/addremotecontrol/`
✅ App deployed to Firebase Hosting
✅ Firebase project: `remote-control-1769298936`
✅ Current URL: https://remote-control-1769298936.web.app

## To Deploy to https://sanmiwagocuisine.com/addremotecontrol/

### Option 1: Add Custom Domain to Firebase (Recommended if entire domain is on Firebase)

1. **Go to Firebase Console:**
   - Visit: https://console.firebase.google.com/project/remote-control-1769298936/hosting
   - Click "Add custom domain"

2. **Add Domain:**
   - Enter: `sanmiwagocuisine.com`
   - Firebase will provide DNS records (A records or CNAME)

3. **Update DNS Records:**
   - Go to your domain registrar (where you manage sanmiwagocuisine.com)
   - Add the DNS records provided by Firebase
   - Wait for DNS propagation (can take up to 24-48 hours)

4. **Verify Domain:**
   - Firebase will automatically verify once DNS records are correct
   - You'll receive an email when verification is complete

5. **Access Your App:**
   - Once verified, your app will be accessible at:
   - `https://sanmiwagocuisine.com/addremotecontrol/`

### Option 2: If Domain Already Has Other Content

If `sanmiwagocuisine.com` already hosts other content, you have two options:

**A. Use a Subdomain:**
- Set up: `addremotecontrol.sanmiwagocuisine.com`
- Add this subdomain to Firebase Hosting
- Access at: `https://addremotecontrol.sanmiwagocuisine.com/`

**B. Use Reverse Proxy:**
- Keep your existing server
- Configure a reverse proxy to route `/addremotecontrol/*` to Firebase Hosting
- This requires server configuration (nginx, Apache, etc.)

## Firebase CLI Commands (Alternative)

If you prefer using CLI, you can also add the domain through:
```bash
firebase hosting:channel:deploy production
```

Then add the custom domain through the Firebase Console.

## Current Configuration

Your `firebase.json` is configured with:
- Base path: `/addremotecontrol/`
- Proper rewrites for SPA routing
- Cache headers for performance

## Next Steps

1. Add the custom domain through Firebase Console
2. Update DNS records at your domain registrar
3. Wait for verification
4. Your app will be live at the custom URL!
