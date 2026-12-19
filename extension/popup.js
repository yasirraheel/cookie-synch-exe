document.getElementById('go').onclick = async () => {
  const token = document.getElementById('token').value;
  const msg = document.getElementById('msg');
  msg.textContent = 'Cookie le raha hai...';
  try {
    let r = await fetch('https://cookie.dumps.cloud/index.php', {headers:{'Authorization':'Bearer '+token}});
    let data = await r.json();
    if (!data.cookies || !data.cookies.length) {
      await fetch('https://cookie.dumps.cloud/index.php/refresh', {headers:{'Authorization':'Bearer '+token}});
      msg.textContent = 'Fresh cookie mangi hai, 20 second baad dobara dabao';
      return;
    }
    for (const c of data.cookies) {
      await chrome.cookies.set({url:'https://'+c.domain.replace(/^\./,''), name:c.name, value:c.value, domain:c.domain, path:c.path||'/', secure:!!c.secure, expirationDate:c.expires||undefined});
    }
    msg.textContent = data.cookies.length + ' cookies lag gayi hain. Google refresh karo.';
  } catch(e) { msg.textContent = 'Error: ' + e.message; }
};
