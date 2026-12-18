import Foundation
import Security
@testable import JuicyCore

/// SYNTHETIC fixtures. The certificate and keys below were generated once with `openssl` for these
/// tests only, are not and never were attached to any device, and protect nothing. All identifiers
/// (UDIDs, host IDs, names, addresses) used in tests are made up.
enum Synthetic {
    static let certificatePEM = """
-----BEGIN CERTIFICATE-----
MIIDBjCCAe6gAwIBAgIUb6Ljz9jvFrG9QWul1m5vlpfCK6UwDQYJKoZIhvcNAQEL
BQAwIjEgMB4GA1UEAwwXanVpY3liYXItdGVzdC1zeW50aGV0aWMwIBcNMjYxMjE4
MTEzNTM3WhgPMjEyNjExMjQxMTM1MzdaMCIxIDAeBgNVBAMMF2p1aWN5YmFyLXRl
c3Qtc3ludGhldGljMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAiJQ9
od3/wTx7sHkzI9225ANfootz5tEm3VwOZSGzlYVL0u744ICb+B4JnAlZOiN5AUis
qT1cIZDBH3q6AxkYlb3I9h8Jvxcpijc0+NyEGAG6viKnp9QZPNgVrzaNgGz6oNLW
k8nEoX4EHDRvv22LpbZWUB/RmBIMAaqtoGO+fxO2KC+WP6/MuOpPmW7aT/KMZUJU
H7d2M0OQkWXVg6IEhVTz6i1e+NupZF0JQvQojMRBx9oqe6KDjj+SwCNpl1l3+X51
pGe0ZMm/cuJxDX/1eRzN9YhzNit0eIAvIJJha7ngjuJjCpeExiWLMDIiGZ11Faob
upSSccaes8Y5Lvg74wIDAQABozIwMDAdBgNVHQ4EFgQUWuBbynhk9MgZP2kTL6Nf
ImqqTikwDwYDVR0TAQH/BAUwAwEB/zANBgkqhkiG9w0BAQsFAAOCAQEAaQPLRsup
YB+vyFOjjRCV1zxXFTiBROGK196Ofy1Zy09rNUAWNacAOTf6E6aR9v9oF6fr+DV3
VQvgxQQRChz/fIQsICu+byHGuRojzbXWYx0IH4fHokeWSTGSa/WfUDmIJfHSTozd
UAykO32BPxTN/qRnYdtgtIKsyRLKx2Mg4uS05PrF2/jyHTWAPdB4FCR3u3FiCSlt
IqXbY7PCxOBFK1KJGmcodjTnVCnbbANS7dNUIl27erzOWyN9vKMXpFKYIfIN6esv
ULzRQ3hst/YBNpbTHP6LncCJCpE//yL3Z+YOzSMg0LnO0hB/6nb9dNd2Xs1dwyaD
DNq1aoYufTceEA==
-----END CERTIFICATE-----
"""
    static let privateKeyPKCS8PEM = """
-----BEGIN PRIVATE KEY-----
MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQCIlD2h3f/BPHuw
eTMj3bbkA1+ii3Pm0SbdXA5lIbOVhUvS7vjggJv4HgmcCVk6I3kBSKypPVwhkMEf
eroDGRiVvcj2Hwm/FymKNzT43IQYAbq+Iqen1Bk82BWvNo2AbPqg0taTycShfgQc
NG+/bYultlZQH9GYEgwBqq2gY75/E7YoL5Y/r8y46k+ZbtpP8oxlQlQft3YzQ5CR
ZdWDogSFVPPqLV7426lkXQlC9CiMxEHH2ip7ooOOP5LAI2mXWXf5fnWkZ7Rkyb9y
4nENf/V5HM31iHM2K3R4gC8gkmFrueCO4mMKl4TGJYswMiIZnXUVqhu6lJJxxp6z
xjku+DvjAgMBAAECggEACJpNx4RUN7e3ksYPkpLEklgkDfj6s+84o3jI71XQGfrr
a73hr0JqkJZTxKBSHnddh9csCPz0cKjNgU4ZqVhLVCNAJUCPPJoY47vWelZpe5mg
SZmlNc0GSe7Sbtbg0tYKc1bUbTqoSAPH/n7PCx+7TBTQGvvmF84LM4+soA2oUhi0
Mg/S20FYozkhfYeuxOIc2EOTxq3nUnCxAvFJRGwNapQ8kv7F3IQPQ+BjpCLZQi8q
M+PEfk2gTBUhiSWgzByiftBkEPlKenBzhBbkaZhX+oG9hdB36Mdq9xXlX7l17zuV
m5LltRmAiBFD+06l9NgBeSlqqgih9jBwjvERNhQsAQKBgQC8a85bsBuUBpDeg2R/
r4VAR9Xg75McxQL93Y4/I8ulsxPYRnc635ySgnHWzDQKJFrhgvKFNa5KG8mhx5lM
PfMYUxCFFiYfdLrOgXXoBYDtKB5XPSWajNSx1R7a1lGG4aWBXE5EwNDm2slGRXrN
e/19ddth5+hqNcOqqENC09hNUwKBgQC5kHi82byph5KzJ1UAi4j5HWW/8oS4qkhM
BwxpXoPmWRj5dF9EJInFBqdCDyd5Ye+NuR+vETvAyHMcvI9zkSACqToqBX1mEhv3
m3H2Jfb/NZm/rZiRo21ZjX9Q9voNmN59g2pdS88yqMSzRNj9FNIuIB/aWmfwvdjc
RPYNugv1MQKBgBYpJ9Ao2lWCoC9LjNpnrmhtCn62LrtHgJ6THFPYxe7rLP5W61cF
Tcj9hp4YzlYTCI1VdWitc55Lvl9Etob9EkZeHqdIf5tbg00edNuhKhS6jzb7fhy7
S5jO1B4w7s3KZEjermXvt6IvQVT+fv8EAkBrSC4vtGopgKXlvGNzvxD5AoGALEuM
RqhDHMS8A//zjnnAbJbT3wnpHJupPlzAXbauDaJfD8zzoLSIHnwEGQS9C4CRSmdS
ZNvcQ5yVvdpU8+VEmt4CgF1nHaJdArIcdgGCAFGvLc4miT1VsPbR2WXbMru3AIcK
MNMT1qfqrFBW67K4qUIJ2HmULidjSNE9WvF6QUECgYEAqdfk7ySeI7puNkMUusQQ
WC7swUNOrhH3UiN+yJ6O1fqHbXb0grtKz9YjKOIo4MprGiREVk6aXXYUX/qSh4Ju
Av8ya5V9KmT9iMtD+KU3yKSJDgnP5hCy6VKdEY3wxXBhiHoinx0UScEqNMLnFTjf
/EfKVvm/gzXOdwq15345X/g=
-----END PRIVATE KEY-----
"""
    static let privateKeyPKCS1PEM = """
-----BEGIN RSA PRIVATE KEY-----
MIIEowIBAAKCAQEAiJQ9od3/wTx7sHkzI9225ANfootz5tEm3VwOZSGzlYVL0u74
4ICb+B4JnAlZOiN5AUisqT1cIZDBH3q6AxkYlb3I9h8Jvxcpijc0+NyEGAG6viKn
p9QZPNgVrzaNgGz6oNLWk8nEoX4EHDRvv22LpbZWUB/RmBIMAaqtoGO+fxO2KC+W
P6/MuOpPmW7aT/KMZUJUH7d2M0OQkWXVg6IEhVTz6i1e+NupZF0JQvQojMRBx9oq
e6KDjj+SwCNpl1l3+X51pGe0ZMm/cuJxDX/1eRzN9YhzNit0eIAvIJJha7ngjuJj
CpeExiWLMDIiGZ11FaobupSSccaes8Y5Lvg74wIDAQABAoIBAAiaTceEVDe3t5LG
D5KSxJJYJA34+rPvOKN4yO9V0Bn662u94a9CapCWU8SgUh53XYfXLAj89HCozYFO
GalYS1QjQCVAjzyaGOO71npWaXuZoEmZpTXNBknu0m7W4NLWCnNW1G06qEgDx/5+
zwsfu0wU0Br75hfOCzOPrKANqFIYtDIP0ttBWKM5IX2HrsTiHNhDk8at51JwsQLx
SURsDWqUPJL+xdyED0PgY6Qi2UIvKjPjxH5NoEwVIYkloMwcon7QZBD5Snpwc4QW
5GmYV/qBvYXQd+jHavcV5V+5de87lZuS5bUZgIgRQ/tOpfTYAXkpaqoIofYwcI7x
ETYULAECgYEAvGvOW7AblAaQ3oNkf6+FQEfV4O+THMUC/d2OPyPLpbMT2EZ3Ot+c
koJx1sw0CiRa4YLyhTWuShvJoceZTD3zGFMQhRYmH3S6zoF16AWA7SgeVz0lmozU
sdUe2tZRhuGlgVxORMDQ5trJRkV6zXv9fXXbYefoajXDqqhDQtPYTVMCgYEAuZB4
vNm8qYeSsydVAIuI+R1lv/KEuKpITAcMaV6D5lkY+XRfRCSJxQanQg8neWHvjbkf
rxE7wMhzHLyPc5EgAqk6KgV9ZhIb95tx9iX2/zWZv62YkaNtWY1/UPb6DZjefYNq
XUvPMqjEs0TY/RTSLiAf2lpn8L3Y3ET2DboL9TECgYAWKSfQKNpVgqAvS4zaZ65o
bQp+ti67R4CekxxT2MXu6yz+VutXBU3I/YaeGM5WEwiNVXVorXOeS75fRLaG/RJG
Xh6nSH+bW4NNHnTboSoUuo82+34cu0uYztQeMO7NymRI3q5l77eiL0FU/n7/BAJA
a0guL7RqKYCl5bxjc78Q+QKBgCxLjEaoQxzEvAP/8455wGyW098J6RybqT5cwF22
rg2iXw/M86C0iB58BBkEvQuAkUpnUmTb3EOclb3aVPPlRJreAoBdZx2iXQKyHHYB
ggBRry3OJok9VbD20dll2zK7twCHCjDTE9an6qxQVuuyuKlCCdh5lC4nY0jRPVrx
ekFBAoGBAKnX5O8kniO6bjZDFLrEEFgu7MFDTq4R91IjfsiejtX6h2129IK7Ss/W
IyjiKODKaxokRFZOml12FF/6koeCbgL/MmuVfSpk/YjLQ/ilN8ikiQ4Jz+YQsulS
nRGN8MVwYYh6Ip8dFEnBKjTC5xU43/xHylb5v4M1zncKted+OV/4
-----END RSA PRIVATE KEY-----
"""
    /// A different key pair: its key does not belong to `certificatePEM`.
    static let otherPrivateKeyPKCS8PEM = """
-----BEGIN PRIVATE KEY-----
MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQC0jImRxkEpfbA4
HZZ/FWHiFIWaZU7gc+3jUMw3Ut8sCKDbLngPzzbLmFg/T/OANnUbhH7MB/ecP3gK
H8DuKttP8boTUyoJ5VPWq4PwR+rt44PdxU0gygsTtF/Dgak7Rr7nK2nh2MK0I7lw
wFyNsJqBZMvJHmnfp19nE/B+MzYJuEUJa0o8FhO9n8VvQQdnW+/hRGSUVcUuJMrm
AirgSXUTufcKwQTnuNiX+6XMX4my4j2RGQOnbztPSex0EcWYb1ULegS80CJb33GP
7KJLboSr6BK1l7YJgS0Q7ROky20lAMGn7XjB2iOxpapAJOrml0Bsf+LwhFJu7BjS
TWmCmlIhAgMBAAECggEAIm2eGgcVC+Vkwf6aYRdht+uz4lIpLVHN7gfNOUt7NPlc
Ow9sY49e4onlYgVL6In54MpuJ1fplojfygZuErxnX6I3mlHEdWieiRPhr+L24G//
CD4ETBla7WH61NwXui7uXkSAB0n/LryVMvPrcjVX8Q6YcXx0MerHnW9G77myNz3y
/GvhMU22gRIo6gGG3+ZWdoXiSjBJiFeB043HBKzWcuUj98rNFGE1GfT108LyC9gA
d4q1Jrm6tZgwGNBw99ayjrx60RQ0FB7dES7yLSptE+seRHYThXQX6StFCW4yx5wz
orGAYJ8Zt+ec9otYv4mbzs4N48zzzrXhnvhZMgNwxQKBgQDk+lujZW6aIJ4edmtT
TLZ4NOSq7DaAc3KlNVBYV0QNf2SGUmqDBrhdTWi3aGHswlwLNfHs7hSgMc/H3vHa
54QS20XX6XRoPBNB0gT/qSxJSQkLDTZijA0bsdQjHN94en3FbFm/tI60f4XVhJr2
FgI8CB9y74sHO2SUs/0JD+U55wKBgQDJ2xf5+6biip4tg3e4n10gt7xnHxtxiZJ+
nS48btgmoJJYQzB9bhNb3TQm5Mi0Vm+ItZcLjQbqh03m3IYpVAbX9xITrd7ZB4Dx
CVm6mVCgvQ/xr5/y6c5WYTliKrsiyBJf6hsQtFGiYzMMbYam+XZyU3/9k/oPSjEq
VgiYHmDitwKBgQCDToZqZupL/FRwR5w4Qo+I01wmIBsJAitGThJq9nASBXHSDUUD
KkFjT9azBmrRaIt76k13fvfY/XeXuGOdEpKMda3RqRCWDY1Fe3heW9cHl5hV/Bep
34JM1Wc/U3lbD3M8WWwGITaMj2xiCw8J+4kAf+/46yEg3pBJLgX2wmTDFQKBgQCs
Ivq/Y6tdZXiet45RExYH4Kf6CL0OhZM4BjJ3ts79odErE6E2VbiMjob64/+ESnGy
06iLYSiUt+3nAggnFlD/uuLfhVaVHaEH7EFor3XinVgLcwmjzV74qtCUtnv/nT6O
LMYH6L31DUNrRbueiP5JYIu1Y4vLnilvQQ7zKnTU4QKBgBkpqFP+1J6kx2PapC5L
dkBGL8iXkG8W6PI/LtU99Bf5HqP7C7y6uGkvCVWPmKN2W5jzmZXxKRxDHmSxdRAv
fQbaUijqLPfFvSbXTnM+tuEthjGDgzO4pgfSoFZdLiv1JXAIrrzfAWUHqC7wlq/+
PsR6c/ZinOFDX5p7mV8Nc2Mq
-----END PRIVATE KEY-----
"""

    /// A second, unrelated self-signed certificate (CN juicybar-test-synthetic-other) generated with
    /// `openssl req -x509` over `otherPrivateKeyPKCS8PEM`. It stands in for an impostor's certificate.
    static let otherCertificatePEM = """
-----BEGIN CERTIFICATE-----
MIIDEjCCAfqgAwIBAgIUJS9w9FUoKNF9PSvgfnFgFeR3dH0wDQYJKoZIhvcNAQEL
BQAwKDEmMCQGA1UEAwwdanVpY3liYXItdGVzdC1zeW50aGV0aWMtb3RoZXIwIBcN
MjYxMjE4MTI0MDUwWhgPMjEyNjExMjQxMjQwNTBaMCgxJjAkBgNVBAMMHWp1aWN5
YmFyLXRlc3Qtc3ludGhldGljLW90aGVyMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A
MIIBCgKCAQEAtIyJkcZBKX2wOB2WfxVh4hSFmmVO4HPt41DMN1LfLAig2y54D882
y5hYP0/zgDZ1G4R+zAf3nD94Ch/A7irbT/G6E1MqCeVT1quD8Efq7eOD3cVNIMoL
E7Rfw4GpO0a+5ytp4djCtCO5cMBcjbCagWTLyR5p36dfZxPwfjM2CbhFCWtKPBYT
vZ/Fb0EHZ1vv4URklFXFLiTK5gIq4El1E7n3CsEE57jYl/ulzF+JsuI9kRkDp287
T0nsdBHFmG9VC3oEvNAiW99xj+yiS26Eq+gStZe2CYEtEO0TpMttJQDBp+14wdoj
saWqQCTq5pdAbH/i8IRSbuwY0k1pgppSIQIDAQABozIwMDAdBgNVHQ4EFgQUqNHB
qmj0ePT03KvGHdusDe7XzxEwDwYDVR0TAQH/BAUwAwEB/zANBgkqhkiG9w0BAQsF
AAOCAQEAYuzEqaYcs/rpK0jiDGFUfM0og63Y4T67JLn9I5VRVZg5hODYAWPz+hUc
IdlySYA9yleORFij7l9bnpygPqDR/doRgXGE3bAB5L/COYQhbe+ccQ3ODYq+JnJn
fAZqWb/+JHD+IHr9uqtVfaGJ37XZnkPj17WHeE+wF4QjKX5JUmL7zELTQmDtGKjy
B5qc8CgW+cAoVOAnpLfg2UDMXpyKjBe4zKRENnCp+9cc8sn0ChMy2onF3zWmd3Qs
MT5P65PjWJOfP8dniL9oIFrP5Zg3/O+s7htdE45TwDmnK6oSiPvym28hbXQ760Lv
Op+RUYa/XNIvdyPOlmeRZ5Foo3M1/g==
-----END CERTIFICATE-----
"""

    /// `deviceCertificatePEM` defaults to the same synthetic certificate the loopback "device" presents.
    static func record(hostID: String = "00000000-TEST-HOST-ID-000000000001",
                       keyPEM: String = privateKeyPKCS8PEM,
                       deviceCertificatePEM: String = certificatePEM) -> PairRecord {
        PairRecord(hostID: hostID, systemBUID: "00000000-TEST-SYSTEM-BUID-000000000001",
                   hostCertificatePEM: Data(certificatePEM.utf8), hostPrivateKeyPEM: Data(keyPEM.utf8),
                   deviceCertificatePEM: Data(deviceCertificatePEM.utf8))
    }

    /// The TLS identity of an impostor: the unrelated certificate with its own key.
    static func impostorIdentity() throws -> SecIdentity {
        try TLSIdentity.make(from: PairRecord(
            hostID: "h", systemBUID: "b", hostCertificatePEM: Data(otherCertificatePEM.utf8),
            hostPrivateKeyPEM: Data(otherPrivateKeyPKCS8PEM.utf8), deviceCertificatePEM: Data(otherCertificatePEM.utf8)))
    }

    /// What usbmuxd would return for a UDID, as plist bytes.
    static func recordPlist(hostID: String = "00000000-TEST-HOST-ID-000000000001") throws -> Data {
        let dict: [String: Any] = [
            "HostID": hostID, "SystemBUID": "00000000-TEST-SYSTEM-BUID-000000000001",
            "HostCertificate": Data(certificatePEM.utf8), "HostPrivateKey": Data(privateKeyPKCS8PEM.utf8),
            "DeviceCertificate": Data(certificatePEM.utf8), "RootCertificate": Data(certificatePEM.utf8), "EscrowBag": Data([1, 2, 3]),
            "WiFiMACAddress": "00:00:00:00:00:01",
        ]
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }
}
