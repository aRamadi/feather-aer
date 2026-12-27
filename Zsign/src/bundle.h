#pragma once
#include "common.h"
#include "json.h"
#include "openssl.h"
#include "macho.h"
#include <vector>
#include <list>
#include <set>
#include <functional>

class ZBundle
{
public:
	ZBundle();

public:
	bool SignFolder(ZSignAsset* pSignAsset,
					const string& strFolder,
					const string& strBundleId,
					const string& strBundleVersion,
					const string& strDisplayName,
					const vector<string>& arrDylibFiles,
					const vector<string>& arrRemoveDylibNames,
					bool bForce,
					bool bWeakInject,
					bool bEnableCache,
					bool bRemoveProvision);

	bool SignFolder(list<ZSignAsset>* pSignAssets,
					const string& strFolder,
					const string& strBundleId,
					const string& strBundleVersion,
					const string& strDisplayName,
					const vector<string>& arrDylibFiles,
					const vector<string>& arrRemoveDylibNames,
					bool bForce,
					bool bWeakInject,
					bool bEnableCache,
					bool bRemoveProvision = false);

private:
	bool SignNode(jvalue& jvNode);
	// strOwnerId is the app or extension the file is in.
	bool SignMachO(ZMachO& macho, bool bForce, const string& strOwnerId, const string& strBundleId, const string& strInfoSHA1, const string& strInfoSHA256, const string& strCodeResData);
	void GetNodeChangedFiles(jvalue& jvNode, bool dontGenerateEmbeddedMobileProvision);
	void GetChangedFiles(jvalue& jvNode, vector<string>& arrChangedFiles);
	bool ModifyPluginsBundleId(const string& strOldBundleId, const string& strNewBundleId);
	bool ModifyBundleInfo(const string& strBundleId, const string& strBundleVersion, const string& strDisplayName);

private:
	bool FindAppFolder(const string& strFolder, string& strAppFolder);
	bool GetObjectsToSign(const string& strFolder, jvalue& jvInfo);
	bool GetSignFolderInfo(const string& strFolder, jvalue& jvNode, bool bGetName = false);

private:
	bool GenerateCodeResources(const string& strFolder, jvalue& jvCodeRes);

private:
	bool			m_bForceSign;
	bool			m_bWeakInject;
	bool			m_bRemoveProvision;
	ZSignAsset*		m_pSignAsset;
	list<ZSignAsset>*	m_pSignAssets;
	vector<string>	m_arrInjectDylibs;
	set<string>		m_setRemoveDylibs;

private:
	void ApplyAppModifications();

public:
	bool		m_bEnableDocuments;
	string		m_strMinVersion;
	bool		m_bRemoveExtensions;
	bool		m_bRemoveWatchApp;
	bool		m_bRemoveUISupportedDevices;
	// Whether to put the profile in app extensions too, and not only in the app.
	bool		m_bProvisionExtensions = false;
	string			m_strAppFolder;

	// Called while signing with how much is done, from 0 to 1.
	std::function<void(double)>	m_fnProgress;

private:
	int64_t	CountWork(jvalue& jvNode);
	void	AddProgress(int64_t nBytes);
	int64_t	m_nWorkTotal = 0;
	int64_t	m_nWorkDone = 0;
	double	m_dReported = 0;
};
