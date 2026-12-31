import { vpnExtension, VpnExtensionAbility } from '@kit.NetworkKit';
import { Want } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import host from 'libconcord_host.so';

export default class FlClashVpn extends VpnExtensionAbility {
  private connection?: vpnExtension.VpnConnection;
  private cancelled: boolean = false;

  onCreate(want: Want): void {
    this.cancelled = false;
    this.open().catch(async (err: Error) => {
      if (this.cancelled) return;
      this.publish('error ' + err.message);
      await this.connection?.destroy().catch(() => {});
    });
  }

  private publish(value: string): void {
    const file = this.context.filesDir + '/vpn.ready';
    const temp = fs.openSync(file + '.tmp', fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(temp.fd, value);
    } finally {
      fs.closeSync(temp);
    }
    fs.renameSync(file + '.tmp', file);
  }

  private async open(): Promise<void> {
    const dir = this.context.filesDir;
    const token = fs.readTextSync(dir + '/vpn.key');
    if (!/^[0-9a-f]{32}$/.test(token)) throw new Error('Invalid session');
    const vpn = vpnExtension.createVpnConnection(this.context);
    this.connection = vpn;
    const config: vpnExtension.VpnConfig = {
      addresses: [{address: {address: '172.19.0.1', family: 1}, prefixLength: 30}],
      routes: [{
        interface: 'tun0', destination: {address: {address: '0.0.0.0', family: 1}, prefixLength: 0},
        gateway: {address: '0.0.0.0', family: 1}, hasGateway: false, isDefaultRoute: true
      }],
      mtu: 1500,
      dnsAddresses: ['172.19.0.2'],
      blockedApplications: [this.context.applicationInfo.name],
      isBlocking: false
    };
    const fd = await vpn.create(config);
    if (this.cancelled) {
      await vpn.destroy();
      return;
    }
    const handle = host.attach(fd, dir + '/core.sock', token);
    this.publish(handle.toString());
  }

  onDestroy(): void {
    this.cancelled = true;
    const file = this.context.filesDir + '/vpn.ready';
    if (fs.accessSync(file)) fs.unlinkSync(file);
    this.connection?.destroy().catch(() => {});
  }
}

