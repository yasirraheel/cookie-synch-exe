Cookie Sync Desktop App v1 - 20Dec2026

Install:
pip install browser-cookie3 requests

Run:
python main.py

How it works:
- Chrome mein main Google account login rakho, Chrome band kar ke app chalao taake cookie file parhi ja sake
- Server URL aur API token daalo
- Start Sync dabao, app har interval par fresh Google cookies server ko bhejegi
- Server agar foran fresh cookie mange to app 15 second ke andar bhej degi

Server side chahiye:
- POST /api/cookies  cookie JSON receive kar ke save kare
- GET /api/cookies/request  {"refresh": true} wapas kare jab user logout ho

Note:
- Google cookie device se bandhi hoti hai, doosri device par expire ho sakti hai
- Account par security alert ya band honay ka khatra hai
- Ye sirf apne account aur apne logon ke liye istemal karo
