// Public test data from KeePassXC's tests/TestPasskeys.cpp, GPL-2.0 or GPL-3.0.
// These keys are published and protect nothing.

const ecPem =
    '-----BEGIN PRIVATE KEY-----'
    'MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQg5DX2R6I37nMSZqCp'
    'XfHlE3UeitkGGE03FqGsdfxIBoOhRANCAAQG7K80W2KRYW0ZWQOmUCrKMcSVqGnl'
    '8Ifl1LgyzQiF3eLuf+kPDukdB4NKAwnbQiSxC9Ml/xgy4VOZtx1CBOeD'
    '-----END PRIVATE KEY-----';

const rsaPem =
    '-----BEGIN PRIVATE KEY-----\n'
    'MIIEvwIBADANBgkqhkiG9w0BAQEFAASCBKkwggSlAgEAAoIBAQC5OHjBHQaRfxxX4WHRmq'
    'q7e7JgTFRs1bd4dIOFAOZnhNE3vAg2IF5VurmeB+9ye9xh7frw8ubrL0cvsBWiJfN5CY3S'
    'YGRLbGTtBC0fZ6OhhhjwvVM1GW6nVeRU66atzuo4NBfYXJWIYECdpRBU4+xsDL4vJnn1mj'
    '05+v/Tqp6Uo1HrEPx9+DcoYJD+cw7+OQ83XeGmjD+Dtm5zNIyYdweaafVR4PEUlB3CYZuO'
    'q9xcpxay3ps2MuYT1zGoiQqk6flad+0tBWGY8LwpCVulXCv7ljNJ4gxgQtOqWX8j2hC0hB'
    'xeqNYDYbrkECid3TsMTEMcV5uaVJXULg4tn6UItA11AgMBAAECggEAC3B0WBxHuieIfllO'
    'OOC4H9/7S7fDH2f7+W2cFtQ6pqo9Cq0WBmkYMmwXx9hpHoq4TnhhHyL9WzPzuKYD0Vx4gv'
    'acV/ckkppFScnQKJ2hF+99Lax1DbU+UImSknfDDFPYbYldb1CD2rpJG1i6X2fRQ6NuK+F7'
    'jE05mqcIyE+ZajK+Ipx8XFmE+tI1EEWsn3CzxMLiTQfXyFt/drM9iGYfcDjYY+q5vzGU3K'
    'xj68gjc96AOra79DGOmwX+4zIwo5sSzI3noHnhWPLsaRtE5jWu21Qkb+1BvBjPmbQfN274'
    'OQfy8/BNNR/NZM1mJm/8x4Mt+h5d946XlIo0AkyYZXY/UQKBgQDYI3G3BCwaYk6MDMeTIa'
    'mRZo25phPtr3if47dhT2xFWJplIt35sW+6KjD6c1Qpb2aGOUh7JPmb57H54OgJmojkS5tv'
    '9YEQZFfgCCZoeuqBx+ArqtJdkXOiNEFS0dpt44I+eO3Do5pnwKRemH+YcqJ/eMH96UMzYD'
    'O7WNsyOyo5UQKBgQDbYU0KbGbTrMEV4T9Q41rZ2TnWzs5moqn2CRtB8LOdKAZUG7FRsw5K'
    'gC1CvFn3Xuk+qphYGUQeJvv7FjxMRUv4BktNpXju6eUj3tWHzI2QOkHaeq/XibwbNomfkd'
    'yTjtLX2+v8DBHcZnCSlukxcJISyPqZ6CnTjXGEEGB+itBI5QKBgQCA+gWttOusguVkZWvi'
    'vL+3aH9CPXy+5WsR3o1boE13xDu+BmR30A5gBTVc/t1GLJf9mMlL0vCwvD5UYoWU1YbC1O'
    'tYkCQIaBiYM8TXrCGseF2pMTJ/a4CZVp10ko3J7W2XYgpgKIzHRQnQ+SeLDT0y3BjHMB9N'
    '1SaJsah7/RphQQKBgQCrL+4yKAzFOJUjQbVqpT8Lp5qeqJofNOdzef+vIOjHxafKkiF4I0'
    'UPlZ276cY6ZfGUWQKwHGcvMDSI5fz/d0OksySn3mvT4uhPaV8urMv6s7sXhY0Zn/0NLy2N'
    'OwDolBarIo2vDKwTVEyb1u75CWKzDemfl66ryj++Uhk6JZAKkQKBgQCcNYVe7m648DzD0n'
    'u93lgetBTaAS1zZmMs8Cinj44v0ksfqxrRBzBZcO9kCQqiJZ7uCAaVYcQ+PwkY+05C+w1+'
    'KvdGcKM+8TQYTQM3s2B9IyKExRS/dbQf9F7stJL+k5vbt6OUerwfmbNI9R3tgDZ4DEfopP'
    'ivs9dnequ9wfaPOw=='
    '\n-----END PRIVATE KEY-----\n';

/// RS256 over [authenticatorData] and the hash of [getClientData].
const rsaSignature =
    'MOGw6KrerCgPf2mPig7FOTFIUDXYAU1v2uZj89_NgQTg2UddWnAB3JId3pa4zXghj8Ckjj'
    'adVOI_LvweJGCEpmPQnRby71yFXnja6jY3woX2b2klG2fB2alGZHHrVg6yVEmnAii4kYSd'
    'moWxI7SmzLftoZfCJNFPFHujx2Pbr-6dIB02sZhtncetT0cpyWobtj9r7C5dIGfmJ5n-Lc'
    'cP-F9gXGqtbN605VrIkC2WNztjdk3dAt5FGM_dlIwSe-vP1dKfIuNqAEbgr2IVZAUFn_Zf'
    'zUo-XbXTysksuz9JZfEopJBiUi9tjQDNvrYQFqB6wDPqkZAomkbRCohUb3TzCg';

const authenticatorData = 'dKbqkhPJnC90siSSsyDPQCYqlMGpUKA5fyklC2CEHvAFAAAAAA';

const getClientData =
    'eyJ0eXBlIjoid2ViYXV0aG4uZ2V0IiwiY2hhbGxlbmdlIjoiOXozNnZUZlFUTDk1TGY3V2'
    '5aZ3l0ZTdvaEdlRi1YUmlMeGtMLUx1R1Uxem9wUm1NSVVBMUxWd3pHcHlJbTFmT0JuMVFu'
    'UmEwUUgyN0FEQWFKR0h5c1EiLCJvcmlnaW4iOiJodHRwczovL3dlYmF1dGhuLmlvIiwiY3'
    'Jvc3NPcmlnaW4iOmZhbHNlfQ';

const getChallenge =
    '9z36vTfQTL95Lf7WnZgyte7ohGeF-XRiLxkL-LuGU1zo'
    'pRmMIUA1LVwzGpyIm1fOBn1QnRa0QH27ADAaJGHysQ';

const createClientData =
    'eyJ0eXBlIjoid2ViYXV0aG4uY3JlYXRlIiwiY2hhbGxlbmdlIjoibFZlSHpWeFdzcjhNUX'
    'hNa1pGMHRpNkZYaGRnTWxqcUt6Z0EtcV96azJNbmlpM2VKNDdWRjk3c3FVb1lrdFZDODVX'
    'QVoxdUlBU20tYV9sREZad3NMZnciLCJvcmlnaW4iOiJodHRwczovL3dlYmF1dGhuLmlvIi'
    'wiY3Jvc3NPcmlnaW4iOmZhbHNlfQ';

const createChallenge =
    'lVeHzVxWsr8MQxMkZF0ti6FXhdgMljqKzgA-q_zk2Mni'
    'i3eJ47VF97sqUoYktVC85WAZ1uIASm-a_lDFZwsLfw';

const credentialId = 'yrzFJ5lwcpTwYMOdXSmxF5b5cYQlqBMzbbU_d-oFLO8';

const keepassXcAaguid = 'fdb141b25d84443e8a354698c205a502';

/// Attestation object for [ecPem] and [credentialId], in hex.
const ecAttestation =
    'a363666d74646e6f6e656761747453746d74a068617574684461746158a474a6ea9213'
    'c99c2f74b22492b320cf40262a94c1a950a0397f29250b60841ef05d00000000fdb141'
    'b25d84443e8a354698c205a5020020cabcc52799707294f060c39d5d29b11796f97184'
    '25a813336db53f77ea052cefa501020326200121582006ecaf345b6291616d195903a6'
    '502aca31c495a869e5f087e5d4b832cd0885dd225820e2ee7fe90f0ee91d07834a0309'
    'db4224b10bd325ff1832e15399b71d4204e783';
